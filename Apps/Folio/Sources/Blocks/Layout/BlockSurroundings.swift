import CoreGraphics
import FolioCore

/// The quotes, callouts and template sections a line is in, and where its words start because of what it is nested in. The lines of a page are flat, so each one draws
/// its own stretch of the bars and fills that run along several of them.
nonisolated struct BlockSurroundings: Hashable {
  struct Band: Hashable {
    enum Kind: Hashable {
      case quote, callout, section
    }

    let kind: Kind
    let color: FolioColor?
    /// From where the words of an unnested block start.
    let x: CGFloat
    let trailing: CGFloat
    /// What it leaves free at the top or the bottom of this line, where it starts or ends; nil where it goes on.
    var topInset: CGFloat?
    var bottomInset: CGFloat?
  }

  /// The blocks it is nested in, nearest first, as far as the column it is in.
  let ancestors: [BlockID]
  /// Outermost first, the line's own one last.
  let bands: [Band]
  let leading: CGFloat
  let trailing: CGFloat
  let top: CGFloat
  let bottom: CGFloat
  /// A block that can hold others and holds none, so there is nothing to click on inside it.
  let isHollow: Bool

  init(of row: BlockRow, in tree: BlockTree, isFirst: Bool = false, isCompact: Bool) {
    let block = tree[row.id]
    let path = tree.ancestors(of: row.id)
    ancestors = Array(path.prefix { tree[$0]?.type != .known(.column) })
    let chain = ancestors.reversed().compactMap { tree[$0] }
    let children = tree.children(of: row.id)
    let showsChildren = !row.isFolded && !children.isEmpty && block?.type != .known(.table) && block?.type != .known(.columns)
    isHollow = children.isEmpty

    var x: CGFloat = 0
    var right: CGFloat = 0
    var made = [Band]()
    func add(_ holder: Block) {
      guard let kind = Band.Kind(holder) else { return }
      made.append(Band(kind: kind, color: holder.attributes.color, x: Self.fitted(x, isCompact: isCompact), trailing: right))
    }
    for holder in chain {
      add(holder)
      x += Self.inset(of: holder)
      right += holder.type == .callout ? BlockMeasure.calloutPadding : 0
    }
    if let block { add(block) }
    leading = Self.fitted(x, isCompact: isCompact)
    trailing = right

    let spacing = BlockMeasure.spacing(of: block, isFirst: isFirst)
    let ownsBand = block.flatMap(Band.Kind.init) != nil
    var above = spacing.top
    if ownsBand, let last = made.indices.last {
      made[last].topInset = spacing.top
      above += made[last].kind == .callout ? BlockMeasure.calloutPadding : 0
    }

    // A band ends below the last of its lines, and one inside another before that one does.
    var ending = [Int]()
    if !showsChildren {
      var child = row.id
      var band = made.count - 1
      if ownsBand, band >= 0 {
        ending.append(band)
        band -= 1
      }
      for holder in ancestors {
        guard tree.children(of: holder).last == child else { break }
        if let block = tree[holder], Band.Kind(block) != nil, band >= 0 {
          ending.append(band)
          band -= 1
        }
        child = holder
      }
    }
    var below = spacing.bottom
    var inset = ending.isEmpty ? 0 : BlockMeasure.bandGap
    for index in ending.reversed() {
      made[index].bottomInset = inset
      inset += made[index].kind == .callout ? BlockMeasure.calloutPadding : 0
    }
    below += inset
    bands = made
    top = above
    bottom = below
  }

  /// Where the words of what is nested in a block start.
  static func inner(of id: BlockID, in tree: BlockTree, isCompact: Bool) -> CGFloat { start(of: id, in: tree, isCompact: isCompact, isInside: true) }
  static func outer(of id: BlockID, in tree: BlockTree, isCompact: Bool) -> CGFloat { start(of: id, in: tree, isCompact: isCompact, isInside: false) }

  private static func start(of id: BlockID, in tree: BlockTree, isCompact: Bool, isInside: Bool) -> CGFloat {
    let path = (isInside ? [id] : []) + tree.ancestors(of: id)
    let holders = path.prefix { tree[$0]?.type != .known(.column) }.compactMap { tree[$0] }
    return fitted(holders.reduce(0) { $0 + inset(of: $1) }, isCompact: isCompact)
  }

  /// How far the words in a block, and what is nested in it, are from where the block starts.
  static func inset(of block: Block) -> CGFloat {
    switch block.type.known {
    case .quote, .conditional: BlockMeasure.barInset
    case .callout: BlockMeasure.calloutPadding + BlockMeasure.calloutIcon
    case .table, .columns: 0
    default: BlockMeasure.indent
    }
  }

  /// On a phone deep nesting would leave no room for words, so from some way on it moves in by less.
  private static func fitted(_ x: CGFloat, isCompact: Bool) -> CGFloat {
    let free: CGFloat = 96
    return isCompact && x > free ? free + (x - free) / 4 : x
  }
}

extension BlockSurroundings.Band.Kind {
  nonisolated init?(_ block: Block) {
    switch block.type.known {
    case .quote: self = .quote
    case .callout: self = .callout
    case .conditional: self = .section
    default: return nil
    }
  }
}
