import Foundation
import ShadowCore

/// Reads text without markup: every line is a paragraph, and lines written as lists and check boxes become them.
public enum PlainTextReader {
  public struct Options: Sendable {
    /// Off, every line stays as it is written.
    public var readsLists = true
    public var limits = MarkupLimits()
    public var makeID: @Sendable () -> UUID = { UUID.v7() }

    public init() {}
  }

  public static func read(_ text: String, options: Options = Options()) throws(FolioError) -> [BlockBranch] {
    try options.limits.check(bytes: text.utf8.count)
    let bytes = MarkupByte.lines(of: text)
    var reader = PlainTextLines(bytes: bytes, maker: BlockMaker(resolver: MarkupResolver(), makeID: options.makeID), readsLists: options.readsLists)
    var start = 0
    while start < bytes.count {
      let end = bytes[start...].firstIndex(of: MarkupByte.newline) ?? bytes.count
      reader.read(start..<end)
      try options.limits.check(blocks: reader.list.entries.count)
      start = end + 1
    }
    return reader.list.branches
  }
}

private struct PlainTextLines {
  private enum Marker {
    case bulleted
    case numbered(Int)
    case todo(Bool)

    var type: BlockType {
      switch self {
      case .bulleted: .bulleted
      case .numbered: .numbered
      case .todo: .todo
      }
    }
  }

  /// An item that lines further in belong to.
  private struct Item {
    var indent: Int
    var marker: Marker
  }

  let bytes: [UInt8]
  let maker: BlockMaker
  let readsLists: Bool
  var list = FlatBranches()
  private var items = [Item]()
  private var isAfterBlank = false

  init(bytes: [UInt8], maker: BlockMaker, readsLists: Bool) {
    self.bytes = bytes
    self.maker = maker
    self.readsLists = readsLists
  }

  mutating func read(_ line: Range<Int>) {
    let bytes = bytes
    var end = line.upperBound
    while end > line.lowerBound, MarkupByte.isWhitespace(bytes[end - 1]) { end -= 1 }
    guard end > line.lowerBound else {
      isAfterBlank = true
      return
    }
    defer { isAfterBlank = false }
    guard readsLists else { return add(.paragraph, line.lowerBound..<end) }
    var start = line.lowerBound
    var indent = 0
    while start < end, MarkupByte.isBlank(bytes[start]) {
      indent = bytes[start] == MarkupByte.tab ? (indent / 4 + 1) * 4 : indent + 1
      start += 1
    }
    if indent == 0, end - start >= 3, bytes[start..<end].allSatisfy({ $0 == UInt8(ascii: "-") }) {
      items = []
      list.entries.append(FlatBranches.Entry(depth: 0, block: maker.block(.divider)))
      return
    }
    if let (marker, body) = marker(from: start, to: end, indent) {
      while let last = items.last, last.indent >= indent { items.removeLast() }
      add(marker.type, body..<end)
      if case .todo(true) = marker { list.entries[list.entries.count - 1].block.isChecked = true }
      items.append(Item(indent: indent, marker: marker))
      return
    }
    let holder = items.lastIndex { $0.indent < indent }
    if let holder, !isAfterBlank, holder == items.count - 1, let last = list.entries.last, last.block.type.known?.isListItem ?? false {
      list.entries[list.entries.count - 1].block.text.append(RichText("\n" + text(start..<end)))
      return
    }
    items.removeSubrange((holder.map { $0 + 1 } ?? 0)...)
    add(.paragraph, (holder == nil ? line.lowerBound : start)..<end)
  }

  private func text(_ range: Range<Int>) -> String {
    let text = bytes.text(range)
    // The line separator breaks a line within a paragraph.
    return text.unicodeScalars.contains("\u{2028}") ? text.replacing("\u{2028}", with: "\n") : text
  }

  private mutating func add(_ type: BlockType, _ range: Range<Int>) {
    list.entries.append(FlatBranches.Entry(depth: min(items.count, MarkupLimits.depth), block: maker.block(type, RichText(text(range)))))
  }

  private func marker(from start: Int, to end: Int, _ indent: Int) -> (Marker, Int)? {
    if let body = checkBox(from: start, to: end) { return (.todo(body.isChecked), body.start) }
    if let body = bullet(from: start, to: end) {
      if let box = checkBox(from: body, to: end) { return (.todo(box.isChecked), box.start) }
      return (.bulleted, body)
    }
    return number(from: start, to: end, indent)
  }

  /// The place after the white space that has to follow a sign.
  private func body(after index: Int, to end: Int) -> Int? {
    var start = index
    while start < end {
      if MarkupByte.isBlank(bytes[start]) { start += 1 } else if start + 1 < end, bytes[start] == 0xC2, bytes[start + 1] == 0xA0 { start += 2 } else { break }
    }
    return start > index || start == end ? start : nil
  }

  private static let bullets = [
    "-", "*", "\u{2022}", "\u{25E6}", "\u{25AA}", "\u{25AB}", "\u{2023}", "\u{2043}", "\u{2013}", "\u{B7}", "\u{25CF}", "\u{25CB}", "\u{25A0}", "\u{F0B7}",
  ].map { Array($0.utf8) }
  /// Letters a word processor writes for the bullets of deeper levels, always with a tab after them.
  private static let letters = ["o", "\u{A7}", "\u{F0A7}"].map { Array($0.utf8) }
  private static let boxes = [("[ ]", false), ("[]", false), ("[x]", true), ("[X]", true), ("\u{2610}", false), ("\u{2611}", true), ("\u{2612}", true)].map {
    (Array($0.0.utf8), $0.1)
  }

  private func has(_ sign: [UInt8], at index: Int, before end: Int) -> Bool { index + sign.count <= end && bytes[index..<index + sign.count].elementsEqual(sign) }

  private func bullet(from start: Int, to end: Int) -> Int? {
    if bytes[start] < 0x80, bytes[start] != UInt8(ascii: "-"), bytes[start] != UInt8(ascii: "*"), bytes[start] != UInt8(ascii: "o") { return nil }
    for sign in Self.bullets where has(sign, at: start, before: end) {
      let next = start + sign.count
      // A lone dash or star is a word; a lone bullet is an item nothing was written in.
      return next == end && sign.count == 1 ? nil : body(after: next, to: end)
    }
    for sign in Self.letters where has(sign, at: start, before: end) && start + sign.count < end && bytes[start + sign.count] == MarkupByte.tab {
      return body(after: start + sign.count, to: end)
    }
    return nil
  }

  private func checkBox(from start: Int, to end: Int) -> (start: Int, isChecked: Bool)? {
    guard start < end, bytes[start] == UInt8(ascii: "[") || bytes[start] == 0xE2 else { return nil }
    for (sign, isChecked) in Self.boxes where has(sign, at: start, before: end) {
      var next = start + sign.count
      if has([0xEF, 0xB8, 0x8F], at: next, before: end) || has([0xEF, 0xB8, 0x8E], at: next, before: end) { next += 3 }
      return body(after: next, to: end).map { ($0, isChecked) }
    }
    return nil
  }

  /// Numbers make a list when they count from one, so that a year or an amount at the start of a line stays what it is.
  private func number(from start: Int, to end: Int, _ indent: Int) -> (Marker, Int)? {
    var index = start
    var number = 0
    while index < end, index - start < 3, MarkupByte.isDigit(bytes[index]) {
      number = number * 10 + Int(bytes[index] - UInt8(ascii: "0"))
      index += 1
    }
    guard index > start, index + 1 < end, bytes[index] == UInt8(ascii: ".") || bytes[index] == UInt8(ascii: ")"), let body = body(after: index + 1, to: end) else { return nil }
    let previous = items.last { $0.indent <= indent }
    if number == 1 { return (.numbered(1), body) }
    guard let previous, previous.indent == indent, case .numbered(let last) = previous.marker, number == last + 1 else { return nil }
    return (.numbered(number), body)
  }
}
