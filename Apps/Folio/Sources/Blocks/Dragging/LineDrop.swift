import FolioCore
import SwiftUI
import UniformTypeIdentifiers

/// What a page takes: blocks of this app, files and pictures, and words and addresses from other apps.
nonisolated enum BlockDropTypes {
  static let blocks = UTType(exportedAs: BlockClipboard.format, conformingTo: .data)
  static let files: [UTType] = [.fileURL, .image, .movie, .audio, .pdf, .archive, .data]
  static let words: [UTType] = [.html, .url, .utf8PlainText, .plainText]
  static let all: [UTType] = [blocks] + words + files
}

/// Somewhere in a page that takes a drop. The platform's views tell it where the pointer is.
@MainActor
protocol PageDropPlace {
  var context: BlockContext { get }
  /// Shows where a drop would go; false where it cannot.
  func hover(at point: CGPoint, in size: CGSize, isMirrored: Bool) -> Bool
  func leave()
  /// The target that was shown last, which is what the owner aimed at.
  func take() -> DropTarget?
}

/// Dropping on one line of the page. Where the pointer is among the blocks is for the core to say.
struct LineDrop: PageDropPlace {
  let context: BlockContext
  let id: BlockID
  let column: BlockColumn
  /// From where the words of an unnested block start.
  let leading: CGFloat

  func target(at point: CGPoint, in size: CGSize, isMirrored: Bool) -> DropTarget? {
    guard context.isEditable else { return nil }
    let span = column.span(in: size.width)
    let frame = LineFrame(size: size, start: span.lowerBound + leading, end: span.upperBound)
    let drag = BlockDrags.shared.current
    return frame.target(at: point, of: id, in: context.model.editor, dragging: drag?.model === context.model ? drag?.ids ?? [] : [], isMirrored: isMirrored)
  }

  func hover(at point: CGPoint, in size: CGSize, isMirrored: Bool) -> Bool {
    let target = target(at: point, in: size, isMirrored: isMirrored)
    context.surface.show(drop: target.map { DropIndicator(line: id, target: $0, in: context.tree, isCompact: context.isCompact) })
    return target != nil
  }

  func leave() { context.surface.endDrop(over: id) }

  func take() -> DropTarget? {
    defer { context.surface.show(drop: nil) }
    guard let drop = context.surface.drop, drop.line == id else { return nil }
    return drop.target
  }
}

/// Dropping below the last block or in a column without any.
struct EndDrop: PageDropPlace {
  let context: BlockContext
  let place: InsertLine.Place
  @Binding var isTargeted: Bool

  func hover(at point: CGPoint, in size: CGSize, isMirrored: Bool) -> Bool {
    isTargeted = context.isEditable && target != nil
    return isTargeted
  }

  func leave() { isTargeted = false }

  func take() -> DropTarget? {
    isTargeted = false
    return target
  }

  private var target: DropTarget? {
    switch place {
    case .end: context.tree.roots.last.map { DropTarget($0, .after) }
    case .column(let id): DropTarget(id, .inside)
    }
  }
}

/// A drop through SwiftUI, for touch.
struct PageDropDelegate: DropDelegate {
  let place: any PageDropPlace
  let size: CGSize
  let isMirrored: Bool

  func validateDrop(info: DropInfo) -> Bool { place.context.isEditable }
  func dropEntered(info: DropInfo) { _ = place.hover(at: info.location, in: size, isMirrored: isMirrored) }
  func dropExited(info: DropInfo) { place.leave() }

  func dropUpdated(info: DropInfo) -> DropProposal? {
    guard place.hover(at: info.location, in: size, isMirrored: isMirrored) else { return DropProposal(operation: .forbidden) }
    return DropProposal(operation: BlockDrags.shared.current == nil ? .copy : .move)
  }

  func performDrop(info: DropInfo) -> Bool {
    guard let target = place.take() else { return false }
    return BlockDropping.accept(info.itemProviders(for: BlockDropTypes.all), at: target, in: place.context)
  }
}

/// Puts what was dropped into the page, whatever brought it.
@MainActor
enum BlockDropping {
  static func accept(_ providers: [NSItemProvider], at target: DropTarget, in context: BlockContext) -> Bool {
    if let drag = BlockDrags.shared.current {
      BlockDrags.shared.end(drag.id)
      return context.model.accept(drag, copying: false, at: target, in: context.view)
    }
    context.model.activate(context.view)
    let files = providers.compactMap(ProvidedFile.source(of:))
    if !files.isEmpty {
      context.model.intake.take(files, into: context.model, at: .drop(target))
      return true
    }
    let words = providers.compactMap(ProvidedWords.init)
    guard !words.isEmpty else { return false }
    context.surface.window?.perform { [model = context.model] in
      var branches = [BlockBranch]()
      for part in words {
        if let read = try await BlockPasteboard.read(part.items()) { branches += read.branches }
      }
      model.drop(branches, at: target)
    }
    return true
  }
}
