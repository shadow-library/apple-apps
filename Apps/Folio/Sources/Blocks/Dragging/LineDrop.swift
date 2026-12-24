import FolioCore
import SwiftUI
import UniformTypeIdentifiers

/// What a page takes: blocks of this app, files and pictures, and words and addresses from other apps.
enum BlockDropTypes {
  static let blocks = UTType(exportedAs: BlockClipboard.format, conformingTo: .data)
  static let files: [UTType] = [.fileURL, .image, .movie, .audio, .pdf, .archive, .data]
  static let words: [UTType] = [.html, .url, .utf8PlainText, .plainText]
  static let all: [UTType] = [blocks] + words + files
}

/// Dropping on one line of the page. The platform's views tell it where the pointer is; where that is among the blocks is for the core to say.
struct LineDrop {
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

  /// Shows where a drop would go; false where it cannot.
  func hover(at point: CGPoint, in size: CGSize, isMirrored: Bool) -> Bool {
    let target = target(at: point, in: size, isMirrored: isMirrored)
    context.surface.show(drop: target.map { DropIndicator(line: id, target: $0, in: context.tree, isCompact: context.isCompact) })
    return target != nil
  }

  func leave() { context.surface.endDrop(over: id) }

  /// The target the line showed last, which is what the owner aimed at.
  func take() -> DropTarget? {
    defer { context.surface.show(drop: nil) }
    guard let drop = context.surface.drop, drop.line == id else { return nil }
    return drop.target
  }
}

/// A drop on a line through SwiftUI, for touch.
struct LineDropDelegate: DropDelegate {
  let line: LineDrop
  let size: CGSize
  let isMirrored: Bool

  func validateDrop(info: DropInfo) -> Bool { line.context.isEditable }
  func dropEntered(info: DropInfo) { _ = line.hover(at: info.location, in: size, isMirrored: isMirrored) }
  func dropExited(info: DropInfo) { line.leave() }

  func dropUpdated(info: DropInfo) -> DropProposal? {
    guard line.hover(at: info.location, in: size, isMirrored: isMirrored) else { return DropProposal(operation: .forbidden) }
    return DropProposal(operation: BlockDrags.shared.current == nil ? .copy : .move)
  }

  func performDrop(info: DropInfo) -> Bool {
    guard let target = line.take() else { return false }
    return BlockDropping.accept(info.itemProviders(for: BlockDropTypes.all), at: target, in: line.context)
  }
}

/// A drop below the last block or in a column without any.
struct EndDrop: DropDelegate {
  let context: BlockContext
  let place: InsertLine.Place
  @Binding var isTargeted: Bool

  func validateDrop(info: DropInfo) -> Bool { context.isEditable && target != nil }
  func dropEntered(info: DropInfo) { isTargeted = true }
  func dropExited(info: DropInfo) { isTargeted = false }
  func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: BlockDrags.shared.current == nil ? .copy : .move) }

  func performDrop(info: DropInfo) -> Bool {
    isTargeted = false
    guard let target else { return false }
    return BlockDropping.accept(info.itemProviders(for: BlockDropTypes.all), at: target, in: context)
  }

  private var target: DropTarget? {
    switch place {
    case .end: context.tree.roots.last.map { DropTarget($0, .after) }
    case .column(let id): DropTarget(id, .inside)
    }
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
    let words = providers.map(ProvidedWords.init)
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

extension PageEditorModel {
  /// Blocks that come from elsewhere, after a while: their target can be gone by then.
  func drop(_ branches: [BlockBranch], at target: DropTarget) {
    guard !branches.isEmpty else { return }
    if editor.tree.contains(target.block), perform({ $0.drop(branches, on: target) }) { return }
    perform { $0.insert(branches, at: BlockPosition(index: $0.tree.roots.count)) }
  }
}
