/// How much a page, or a part of it, holds. Words of scripts written without spaces are counted by their characters, as word processors do.
public struct PageStatistics: Hashable, Sendable {
  public static let wordsPerMinute = 230
  public static let charactersPerMinute = 500

  public private(set) var blocks = 0
  /// Words with spaces between them, and characters of scripts without spaces.
  public private(set) var words = 0
  public private(set) var characters = 0
  public private(set) var charactersWithoutSpaces = 0
  private var unspacedCharacters = 0

  public init(of tree: BlockTree) {
    self.init(of: tree, tree.ordered)
  }

  /// Counts the given blocks alone, not what is nested in them.
  public init(of tree: BlockTree, _ ids: some Sequence<BlockID>) {
    for id in ids {
      guard let block = tree[id] else { continue }
      if block.type.known?.requiredParent == nil, block.type != .columns { blocks += 1 }
      add(block.text)
      if block.attributes.members[AttributeMember.caption] != nil { add(block.attributes.caption) }
      if block.type == .tableRow { for cell in block.attributes.cells.values { add(cell) } }
    }
  }

  public init(of text: RichText) {
    add(text)
  }

  public var readingSeconds: Int {
    ((words - unspacedCharacters) * 60 + Self.wordsPerMinute - 1) / Self.wordsPerMinute + (unspacedCharacters * 60 + Self.charactersPerMinute - 1) / Self.charactersPerMinute
  }

  /// Whole minutes, rounded up, so that a page with any words takes at least one.
  public var readingMinutes: Int { (readingSeconds + 59) / 60 }

  private mutating func add(_ text: RichText) {
    enum Position { case outside, inWord, afterJoiner }
    var position = Position.outside
    for character in text.plain {
      if !character.isNewline { characters += 1 }
      guard !character.isWhitespace else {
        position = .outside
        continue
      }
      charactersWithoutSpaces += 1
      if Self.isUnspaced(character) {
        words += 1
        unspacedCharacters += 1
        position = .outside
      } else if character.isLetter || character.isNumber {
        if position == .outside { words += 1 }
        position = .inWord
      } else {
        // An apostrophe, a hyphen or a point inside a word does not end it.
        position = position == .inWord && "'\u{2019}-.,_".contains(character) ? .afterJoiner : .outside
      }
    }
  }

  private static func isUnspaced(_ character: Character) -> Bool {
    guard let scalar = character.unicodeScalars.first else { return false }
    return switch scalar.value {
    case 0x0E00...0x0EFF, 0x1000...0x109F, 0x1780...0x17FF, 0x3005...0x3007, 0x3041...0x309F, 0x30A1...0x30FA, 0x30FC...0x30FF, 0x31F0...0x31FF, 0x3400...0x4DBF, 0x4E00...0x9FFF,
      0xF900...0xFAFF, 0xFF66...0xFF9D, 0x20000...0x3FFFF:
      true
    default: false
    }
  }
}
