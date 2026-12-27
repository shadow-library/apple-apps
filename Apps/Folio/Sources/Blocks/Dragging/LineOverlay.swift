import FolioCore
import ShadowDesignSystem
import SwiftUI
import UniformTypeIdentifiers

#if os(macOS)
  import AppKit

  /// Takes drops anywhere on a line. It lies over the text views, which would take the words of dragged blocks for themselves, and lets every click through.
  struct LineOverlay: View {
    let context: BlockContext
    let line: LineDrop
    /// Words and addresses from other apps go to the text under the pointer where there is one.
    let takesWords: Bool

    // Accessibility finds nothing under a view of AppKit, even one that lets clicks through.
    var body: some View { if context.isEditable { DropCatcher(place: line, takesWords: takesWords).accessibilityHidden(true) } }
  }

  struct DropCatcher: NSViewRepresentable {
    let place: any PageDropPlace
    let takesWords: Bool

    func makeNSView(context: Context) -> DropCatcherView { DropCatcherView() }

    func updateNSView(_ view: DropCatcherView, context: Context) {
      view.place = place
      view.isMirrored = context.environment.layoutDirection == .rightToLeft
      view.takesWords = takesWords
    }
  }

  final class DropCatcherView: NSView {
    var place: (any PageDropPlace)?
    var isMirrored = false
    var takesWords: Bool? {
      didSet { if takesWords != oldValue { register() } }
    }

    private static let marker = NSPasteboard.PasteboardType(BlockDrags.marker)
    private static let blocks = NSPasteboard.PasteboardType(BlockClipboard.format)

    override var isFlipped: Bool { true }
    /// Clicks go through to the text; while blocks are dragged there are none.
    override func hitTest(_ point: NSPoint) -> NSView? { BlockDrags.shared.current == nil ? nil : super.hitTest(point) }

    private func register() {
      let promises = NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
      let words: [NSPasteboard.PasteboardType] = takesWords == true ? [.string, .html, .URL] : []
      registerForDraggedTypes([Self.marker, Self.blocks, .fileURL, .png, .tiff] + promises + words)
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { hover(sender) }
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { hover(sender) }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) { place?.leave() }
    override func draggingEnded(_ sender: any NSDraggingInfo) { place?.leave() }
    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool { true }

    private func drag(_ sender: any NSDraggingInfo) -> BlockDrag? { BlockDrags.shared.drag(sender.draggingPasteboard.data(forType: Self.marker)) }

    private func isCopying(_ sender: any NSDraggingInfo) -> Bool { !sender.draggingSourceOperationMask.contains(.move) }

    private func hover(_ sender: any NSDraggingInfo) -> NSDragOperation {
      guard let place else { return [] }
      let point = convert(sender.draggingLocation, from: nil)
      scroll(at: sender.draggingLocation)
      guard place.hover(at: point, in: bounds.size, isMirrored: isMirrored) else { return [] }
      return drag(sender) == nil || isCopying(sender) ? .copy : .move
    }

    /// A page is longer than its window, and the pointer cannot scroll while it holds something.
    private func scroll(at location: NSPoint) {
      guard let scroller = enclosingScrollView, let document = scroller.documentView else { return }
      let clip = scroller.contentView
      let y = clip.convert(location, from: nil).y - clip.bounds.minY
      let step = DragScrolling.step(at: clip.isFlipped ? y : clip.bounds.height - y, height: clip.bounds.height)
      guard step != 0 else { return }
      let highest = max(document.frame.height - clip.bounds.height, 0)
      let goal = min(max(clip.bounds.minY + (clip.isFlipped ? step : -step), 0), highest)
      guard goal != clip.bounds.minY else { return }
      clip.scroll(to: NSPoint(x: clip.bounds.minX, y: goal))
      scroller.reflectScrolledClipView(clip)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
      guard let place, let target = place.take() else { return false }
      let model = place.context.model
      let view = place.context.view
      if let drag = drag(sender) {
        let isCopying = isCopying(sender)
        BlockDrags.shared.end(drag.id)
        return model.accept(drag, copying: isCopying, at: target, in: view)
      }
      model.activate(view)
      let board = sender.draggingPasteboard
      if let promises = board.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil) as? [NSFilePromiseReceiver], !promises.isEmpty {
        model.intake.take(promises.map(PromisedFile.source(of:)), into: model, at: .drop(target))
        return true
      }
      let items = BlockPasteboard.items(on: board)
      switch items.attachment {
      case .files(let urls):
        model.intake.take(urls.map { .file($0) }, into: model, at: .drop(target))
        return true
      case .image(let data, let type):
        model.intake.take([.data(data, type: type, name: nil)], into: model, at: .drop(target))
        return true
      default: break
      }
      place.context.surface.window?.perform {
        if let read = try await BlockPasteboard.read(items.words) { model.drop(read.branches, at: target) }
      }
      return true
    }
  }

  /// A file another app writes only once it is asked to, such as a picture from Photos or from a browser. It says so on a thread of its own.
  nonisolated enum PromisedFile {
    static func source(of promise: NSFilePromiseReceiver) -> IncomingFile {
      let name = promise.fileNames.first ?? ""
      let (stream, continuation) = AsyncThrowingStream.makeStream(of: IncomingFile.self)
      let folder = FileManager.default.temporaryDirectory.appending(path: "Attachments/\(UUID().uuidString)", directoryHint: .isDirectory)
      do {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: OperationQueue()) { url, error in
          if error == nil { continuation.yield(.temporary(url)) }
          continuation.finish(throwing: error)
        }
      } catch {
        continuation.finish(throwing: error)
      }
      return .promised {
        for try await source in stream { return source }
        throw AttachmentRefusal.unreadable(name: name)
      }
    }
  }
#else
  /// Takes drops anywhere on a line while blocks of this app are dragged. The text views under it would take their words for themselves; at any other time it is not
  /// there, so that touches reach the text.
  struct LineOverlay: View {
    let context: BlockContext
    let line: LineDrop
    let takesWords: Bool
    @Environment(\.layoutDirection) private var direction
    @State private var size = CGSize.zero

    var body: some View {
      if context.isEditable {
        Color.clear
          .onGeometryChange(for: CGSize.self, of: \.size) { size = $0 }
          .allowsHitTesting(false)
          .overlay {
            if BlockDrags.shared.current != nil {
              Color.clear.contentShape(Rectangle())
                .onDrop(of: BlockDropTypes.all, delegate: PageDropDelegate(place: line, size: size, isMirrored: direction == .rightToLeft))
            }
          }
          .accessibilityHidden(true)
      }
    }
  }

  /// Files, pictures, words and addresses other apps bring, where no text takes them itself.
  struct ExternalDrop: ViewModifier {
    let line: LineDrop
    @Environment(\.layoutDirection) private var direction
    @State private var size = CGSize.zero

    func body(content: Content) -> some View {
      content
        .onGeometryChange(for: CGSize.self, of: \.size) { size = $0 }
        .onDrop(of: BlockDropTypes.all, delegate: PageDropDelegate(place: line, size: size, isMirrored: direction == .rightToLeft))
    }
  }
#endif
