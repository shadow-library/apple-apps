import Foundation
import ShadowCore

/// Where text the owner types can be: a block's own line, the caption of a picture or file, or a cell of a table row.
public enum TextPlace: Hashable, Sendable {
  case text(BlockID)
  case caption(BlockID)
  case cell(BlockID, column: String)

  public var block: BlockID {
    switch self {
    case .text(let id), .caption(let id), .cell(let id, _): id
    }
  }
}

/// A caret or a range in one text, in UTF-16 offsets.
public struct TextSelection: Hashable, Sendable {
  public var place: TextPlace
  public var range: Range<Int>

  public init(_ place: TextPlace, _ range: Range<Int>) {
    self.place = place
    self.range = range
  }

  public init(_ place: TextPlace, caret: Int) {
    self.init(place, caret..<caret)
  }

  public var isCaret: Bool { range.isEmpty }
}

public enum EditorSelection: Hashable, Sendable {
  case none
  case text(TextSelection)
  /// Whole blocks, in reading order.
  case blocks([BlockID])

  public static func caret(_ id: BlockID, _ offset: Int) -> EditorSelection { .text(TextSelection(.text(id), caret: offset)) }

  /// The block with the caret, or the selected ones.
  public var blockIDs: [BlockID] {
    switch self {
    case .none: []
    case .text(let selection): [selection.place.block]
    case .blocks(let ids): ids
    }
  }
}

extension BlockTree {
  /// Nil when the place holds no text the owner can edit.
  public func text(at place: TextPlace) -> RichText? {
    guard let block = self[place.block], let type = block.type.known else { return nil }
    switch place {
    case .text: return type.hasText ? block.text : nil
    case .caption: return type.hasCaption ? block.attributes.caption : nil
    case .cell(let row, let column):
      guard type == .tableRow else { return nil }
      if let text = block.attributes.members["cells"]?[column].flatMap(RichText.init(stored:)) { return text }
      guard let table = parent(of: row), let shown = self[table], shown.type == .table else { return nil }
      let isColumn = shown.attributes.tableColumns.contains { $0.id == column } || self.table(table)?.columns.contains { $0.id == column } ?? false
      return isColumn ? .empty : nil
    }
  }

  mutating func setText(_ text: RichText, at place: TextPlace) {
    update(place.block) { block in
      switch place {
      case .text: block.text = block.type == .code ? text.unstyled : text
      case .caption: block.attributes.caption = text
      case .cell(_, let column):
        // Setting the cells as a whole would drop those this build cannot read.
        var cells = block.attributes.members["cells"]?.objectValue ?? [:]
        cells[column] = text.isEmpty ? nil : text.stored
        block.attributes.members["cells"] = cells.isEmpty ? nil : .object(cells)
      }
    }
  }
}

extension BlockType {
  public var hasCaption: Bool { self == .image || self == .file || self == .bookmark }
}

extension RichText {
  /// The words alone, as code holds them.
  var unstyled: RichText { spans.allSatisfy { $0.style == .plain } ? self : RichText(plain) }

  /// A range inside the text that cuts neither a character nor a mention, which are edited whole. A caret stays a caret.
  public func fitted(_ range: Range<Int>) -> Range<Int> {
    let length = length
    let lower = min(max(range.lowerBound, 0), length)
    let upper = min(max(range.upperBound, lower), length)
    guard lower < upper else {
      let caret = whole(around: lower).map { lower - $0.lowerBound < $0.upperBound - lower ? $0.lowerBound : $0.upperBound } ?? lower
      return caret..<caret
    }
    return (whole(around: lower)?.lowerBound ?? lower)..<(whole(around: upper)?.upperBound ?? upper)
  }

  /// The mention or character an offset is in the middle of.
  private func whole(around offset: Int) -> Range<Int>? {
    var start = 0
    for span in spans {
      let units = span.text.utf16
      let end = start + units.count
      guard offset < end else {
        start = end
        continue
      }
      guard offset > start else { return nil }
      if span.style.isMention { return start..<end }
      let index = units.index(units.startIndex, offsetBy: offset - start)
      if String.Index(index, within: span.text) != nil { return nil }
      let characters = span.text.rangeOfComposedCharacterSequence(at: index)
      return (start + units.distance(from: units.startIndex, to: characters.lowerBound))..<(start + units.distance(from: units.startIndex, to: characters.upperBound))
    }
    return nil
  }

  /// Where an offset is after the text became another one: it keeps its distance from the end it is nearer to unchanged, or goes to the end of what changed.
  public func offset(_ offset: Int, in changed: RichText) -> Int {
    let change = Self.change(from: self, to: changed)
    let moved =
      if offset <= change.old.lowerBound {
        offset
      } else if offset >= change.old.upperBound {
        offset - change.old.upperBound + change.new.upperBound
      } else {
        min(offset, change.new.upperBound)
      }
    return changed.fitted(moved..<moved).lowerBound
  }

  /// The one stretch of UTF-16 units in which two texts differ.
  static func change(from old: RichText, to new: RichText) -> (old: Range<Int>, new: Range<Int>) {
    let (before, after) = (Array(old.plain.utf16), Array(new.plain.utf16))
    let shortest = min(before.count, after.count)
    var prefix = 0
    while prefix < shortest, before[prefix] == after[prefix] { prefix += 1 }
    var suffix = 0
    while suffix < shortest - prefix, before[before.count - 1 - suffix] == after[after.count - 1 - suffix] { suffix += 1 }
    return (prefix..<(before.count - suffix), prefix..<(after.count - suffix))
  }
}
