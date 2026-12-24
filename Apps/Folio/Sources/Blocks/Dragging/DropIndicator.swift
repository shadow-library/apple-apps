import CoreGraphics
import FolioCore

/// Where the dragged blocks would go, for the line under the pointer to draw. The target can be another block than the line: a block nested deeper ends its holder.
nonisolated struct DropIndicator: Hashable {
  let line: BlockID
  let target: DropTarget
  /// From where the words of an unnested block start.
  let x: CGFloat

  init(line: BlockID, target: DropTarget, in tree: BlockTree, isCompact: Bool) {
    self.line = line
    self.target = target
    x =
      target.edge == .inside
      ? BlockSurroundings.inner(of: target.block, in: tree, isCompact: isCompact) : BlockSurroundings.outer(of: target.block, in: tree, isCompact: isCompact)
  }
}

/// Where a line's block is within the line, so that a point in the line can be told to the core.
nonisolated struct LineFrame: Hashable {
  var size = CGSize.zero
  /// Where its words start and end, in the line's own coordinates.
  var start: CGFloat = 0
  var end: CGFloat = 0

  func target(at point: CGPoint, of id: BlockID, in editor: EditorState, dragging ids: [BlockID], isMirrored: Bool = false) -> DropTarget? {
    let x = isMirrored ? size.width - point.x : point.x
    let frame = BlockFrame(id: id, x: start, y: 0, width: max(end - start, 1), height: max(size.height, 1))
    return editor.dropTarget(x: x, y: min(max(point.y, 0), max(size.height - 0.5, 0)), frames: [frame], dragging: ids)
  }
}

/// How fast a page scrolls while something is held near its upper or lower edge, in points for each turn.
nonisolated enum DragScrolling {
  static let edge: CGFloat = 56
  static let fastest: CGFloat = 18

  static func step(at y: CGFloat, height: CGFloat) -> CGFloat {
    guard height > edge * 2 else { return 0 }
    if y < edge { return -fastest * min((edge - y) / edge, 1) }
    if y > height - edge { return fastest * min((y - height + edge) / edge, 1) }
    return 0
  }
}
