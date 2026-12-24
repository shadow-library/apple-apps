import Foundation

/// Finds a text in a page's blocks, and replaces it, without touching the store: the editor takes the edited tree as one step of its own. Letter case and accents
/// make no difference unless asked for.
public struct FindInPage: Sendable, Hashable {
  public struct Options: Sendable, Hashable {
    public var matchesCase: Bool
    public var wholeWords: Bool

    public init(matchesCase: Bool = false, wholeWords: Bool = false) {
      self.matchesCase = matchesCase
      self.wholeWords = wholeWords
    }
  }

  /// Which of a block's texts.
  public enum Part: Sendable, Hashable {
    case text
    case caption
    /// A table row's cell, by the id of its column.
    case cell(String)
  }

  public struct Match: Sendable, Hashable {
    public let block: BlockID
    public let part: Part
    /// In UTF-16 offsets.
    public let range: Range<Int>
    /// A mention shows another page's title or a date, which is not this page's to replace.
    public let isReplaceable: Bool

    /// Where the caret goes for it.
    public var place: TextPlace {
      switch part {
      case .text: .text(block)
      case .caption: .caption(block)
      case .cell(let column): .cell(block, column: column)
      }
    }
  }

  public let text: String
  public let options: Options
  /// In reading order.
  public let matches: [Match]
  private let order: [BlockID: Int]

  public init(_ text: String, options: Options = Options(), in tree: BlockTree) {
    self.text = text
    self.options = options
    let blocks = tree.ordered
    order = Dictionary(uniqueKeysWithValues: blocks.enumerated().map { ($1, $0) })
    matches = text.isEmpty ? [] : blocks.flatMap { Self.matches(of: text, options, on: $0, in: tree) }
  }

  public func index(of match: Match) -> Int? { matches.firstIndex(of: match) }

  /// The match after one, going on at the top after the last. The first for nil.
  public func next(after match: Match?) -> Match? {
    guard let index = match.flatMap(index(of:)) else { return matches.first }
    return matches[(index + 1) % matches.count]
  }

  /// The match before one, going on at the bottom before the first. The last for nil.
  public func previous(before match: Match?) -> Match? {
    guard let index = match.flatMap(index(of:)) else { return matches.last }
    return matches[(index + matches.count - 1) % matches.count]
  }

  /// The first match at a place in the page or after it, or the first of all.
  public func first(from block: BlockID, offset: Int = 0) -> Match? {
    guard let place = order[block] else { return matches.first }
    return matches.first { match in
      guard let other = order[match.block], other >= place else { return false }
      return other > place || match.part != .text || match.range.lowerBound >= offset
    } ?? matches.first
  }

  /// The tree with one match replaced, in the style its first character has. It is unchanged when the words are not there any more or belong to a mention.
  public func replacing(_ match: Match, with replacement: String, in tree: BlockTree) -> BlockTree { replacing([match], with: replacement, in: tree).tree }

  /// The tree with every match replaced, and how many were.
  public func replacingAll(with replacement: String, in tree: BlockTree) -> (tree: BlockTree, count: Int) {
    replacing(FindInPage(text, options: options, in: tree).matches, with: replacement, in: tree)
  }

  private func replacing(_ matches: [Match], with replacement: String, in tree: BlockTree) -> (tree: BlockTree, count: Int) {
    var tree = tree
    var count = 0
    for (block, matches) in Dictionary(grouping: matches, by: \.block) {
      let present = Set(Self.matches(of: text, options, on: block, in: tree))
      let replaced = matches.filter { $0.isReplaceable && present.contains($0) }
      guard !replaced.isEmpty else { continue }
      count += replaced.count
      tree.update(block) { block in
        // From the end on, so that the ranges before stay right.
        for match in replaced.sorted(by: { $0.range.lowerBound > $1.range.lowerBound }) {
          block[match.part] = block[match.part].replacing(match.range, with: RichText(replacement, block[match.part].slice(match.range).spans.first?.style ?? .plain))
        }
      }
    }
    return (tree, count)
  }

  private static func matches(of text: String, _ options: Options, on id: BlockID, in tree: BlockTree) -> [Match] {
    guard let block = tree[id] else { return [] }
    return parts(of: block, in: tree).flatMap { part in
      let content = block[part]
      let plain = content.plain
      let found = SearchFolding.ranges(of: text, in: plain, options: options.matchesCase ? [] : SearchFolding.options)
      guard !found.isEmpty else { return [Match]() }
      let mentions = content.mentions
      return found.filter { !options.wholeWords || WordBounds.isWhole($0, in: plain) }
        .map { range in Match(block: id, part: part, range: range, isReplaceable: !mentions.contains { $0.overlaps(range) }) }
    }
  }

  /// The texts the block shows; what it kept from having been of another type is not among them.
  private static func parts(of block: Block, in tree: BlockTree) -> [Part] {
    switch block.type.known {
    case .image, .file, .bookmark: return [.caption]
    case .tableRow:
      let cells = block.attributes.cells
      let columns = tree.parent(of: block.id).flatMap { tree[$0] }?.attributes.tableColumns.map(\.id) ?? cells.keys.sorted()
      var seen = Set<String>()
      return columns.filter { cells[$0] != nil && seen.insert($0).inserted }.map { .cell($0) }
    case let type?: return type.hasText ? [.text] : []
    case nil: return []
    }
  }
}

extension Block {
  fileprivate subscript(part: FindInPage.Part) -> RichText {
    get {
      switch part {
      case .text: text
      case .caption: attributes.caption
      case .cell(let column): attributes.cells[column] ?? .empty
      }
    }
    set {
      switch part {
      case .text: text = newValue
      case .caption: attributes.caption = newValue
      case .cell(let column): attributes.cells[column] = newValue
      }
    }
  }
}

extension RichText {
  fileprivate var mentions: [Range<Int>] {
    var ranges = [Range<Int>]()
    var start = 0
    for span in spans {
      let end = start + span.text.utf16.count
      if span.style.isMention { ranges.append(start..<end) }
      start = end
    }
    return ranges
  }
}
