import Foundation

public enum CSVSeparator: Hashable, Sendable, CaseIterable {
  case comma
  case semicolon
  case tab
  case bar

  var byte: UInt8 {
    switch self {
    case .comma: UInt8(ascii: ",")
    case .semicolon: UInt8(ascii: ";")
    case .tab: MarkupByte.tab
    case .bar: UInt8(ascii: "|")
    }
  }
}

/// The records of a CSV file, all of one width.
public struct CSVTable: Hashable, Sendable {
  public var rows: [[String]]
  public var separator: CSVSeparator

  public init(rows: [[String]] = [], separator: CSVSeparator = .comma) {
    self.rows = rows
    self.separator = separator
  }

  public var width: Int { rows.first?.count ?? 0 }

  public func column(_ index: Int, from row: Int = 0) -> [String] { rows.dropFirst(row).map { $0.indices.contains(index) ? $0[index] : "" } }
}

/// Reads CSV as RFC 4180 has it and as spreadsheets really write it: any line ending, line breaks within quotes, rows of different length, and other separators,
/// which the file's first rows give away.
public enum CSVReader {
  /// More cells than this are refused.
  public static let maximumCells = 5_000_000

  /// Without a separator, the one is taken that splits the first rows into the same number of cells.
  public static func read(_ data: Data, separator: CSVSeparator? = nil, limits: MarkupLimits = MarkupLimits()) throws(FolioError) -> CSVTable {
    try limits.check(bytes: data.count)
    return try read(MarkupText.decode(data), separator: separator, limits: limits)
  }

  /// `limits.blocks` bounds the rows.
  public static func read(_ text: String, separator: CSVSeparator? = nil, limits: MarkupLimits = MarkupLimits()) throws(FolioError) -> CSVTable {
    try limits.check(bytes: text.utf8.count)
    let bytes = [UInt8](text.utf8)
    var start = bytes.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0
    let named = separatorLine(bytes, from: &start)
    let chosen = separator ?? named ?? detected(bytes, from: start)
    var records = CSVRecords(bytes, from: start, separator: chosen.byte)
    var rows = [[String]]()
    var width = 0
    while let row = records.next() {
      try limits.check(blocks: rows.count + 1)
      width = max(width, row.lastIndex { !$0.isEmpty }.map { $0 + 1 } ?? 0)
      rows.append(row)
      guard rows.count * width <= maximumCells else { throw .markupTooLarge(rows.count * width, maximumCells, "cells") }
    }
    // A line without anything in it is no record, but in a list of one column it is an empty value.
    if width > 1 { rows.removeAll { $0.count == 1 && $0[0].isEmpty } }
    while let last = rows.last, last.allSatisfy(\.isEmpty) { rows.removeLast() }
    for index in rows.indices where rows[index].count != width {
      if rows[index].count > width { rows[index].removeSubrange(width...) } else { rows[index] += Array(repeating: "", count: width - rows[index].count) }
    }
    return CSVTable(rows: rows, separator: chosen)
  }

  /// The cells of text a spreadsheet copied: tabs between, and as many in each row. Nil for any other text, also for lines that only begin with tabs.
  static func grid(in text: String) -> [[String]]? {
    let bytes = [UInt8](text.utf8)
    guard bytes.contains(MarkupByte.tab) else { return nil }
    var records = CSVRecords(bytes, from: 0, separator: MarkupByte.tab)
    var rows = [[String]]()
    while let row = records.next() {
      guard row.count == rows.first?.count ?? row.count, row.count > 1 else { return nil }
      rows.append(row)
    }
    return rows.contains { !$0[0].isEmpty } ? rows : nil
  }

  /// A first line such as `sep=;`, which spreadsheets take for a hint and never show.
  private static func separatorLine(_ bytes: [UInt8], from start: inout Int) -> CSVSeparator? {
    guard MarkupByte.has("sep=", at: start, in: bytes), start + 4 < bytes.count, let separator = CSVSeparator.allCases.first(where: { $0.byte == bytes[start + 4] }) else {
      return nil
    }
    var end = start + 5
    guard end == bytes.count || bytes[end] == 0x0D || bytes[end] == MarkupByte.newline else { return nil }
    if end < bytes.count, bytes[end] == 0x0D { end += 1 }
    if end < bytes.count, bytes[end] == MarkupByte.newline { end += 1 }
    start = end
    return separator
  }

  private static func detected(_ bytes: [UInt8], from start: Int) -> CSVSeparator {
    let sample = Array(bytes[start..<min(start + 1 << 18, bytes.count)])
    var best: (separator: CSVSeparator, share: Double) = (.comma, 0)
    // The comma comes last: it is the one that also stands in texts and numbers.
    for separator in [CSVSeparator.tab, .semicolon, .bar, .comma] {
      var records = CSVRecords(sample, from: 0, separator: separator.byte)
      var widths = [Int]()
      while widths.count < 60, let row = records.next() { if row.count > 1 || !row[0].isEmpty { widths.append(row.count) } }
      guard let first = widths.first, first > 1 else { continue }
      let share = Double(widths.count { $0 == first }) / Double(widths.count)
      if share > best.share { best = (separator, share) }
    }
    return best.separator
  }
}

/// One record after another. A quote that nothing closes is an ordinary character, so that one stray quote does not swallow the rest of the file.
private struct CSVRecords {
  private static let quote = UInt8(ascii: "\"")
  /// After so many quotes without an end the file is taken for one that does not quote.
  private static let strayQuotes = 8

  private let bytes: [UInt8]
  private let separator: UInt8
  private var index: Int
  private var strays = 0

  init(_ bytes: [UInt8], from start: Int, separator: UInt8) {
    self.bytes = bytes
    self.separator = separator
    index = start
  }

  mutating func next() -> [String]? {
    guard index < bytes.count else { return nil }
    var row = [String]()
    while true {
      row.append(field())
      guard index < bytes.count else { return row }
      let byte = bytes[index]
      index += 1
      if byte == separator {
        if index == bytes.count { return row + [""] }
        continue
      }
      if byte == 0x0D, index < bytes.count, bytes[index] == MarkupByte.newline { index += 1 }
      return row
    }
  }

  private mutating func field() -> String {
    let bytes = bytes
    let separator = separator
    let start = index
    if strays < Self.strayQuotes {
      var open = index
      while open < bytes.count, bytes[open] != separator, MarkupByte.isBlank(bytes[open]) { open += 1 }
      if open < bytes.count, bytes[open] == Self.quote {
        if let text = quoted(from: open + 1) { return text }
        strays += 1
      }
    }
    var end = start
    while end < bytes.count, bytes[end] != separator, bytes[end] != MarkupByte.newline, bytes[end] != 0x0D { end += 1 }
    index = end
    return bytes.text(start..<end)
  }

  private mutating func quoted(from start: Int) -> String? {
    let bytes = bytes
    var text = [UInt8]()
    var from = start
    var end = start
    while true {
      while end < bytes.count, bytes[end] != Self.quote { end += 1 }
      guard end < bytes.count else { return nil }
      text += bytes[from..<end]
      guard end + 1 < bytes.count, bytes[end + 1] == Self.quote else { break }
      text.append(Self.quote)
      end += 2
      from = end
    }
    from = end + 1
    end = from
    while end < bytes.count, bytes[end] != separator, bytes[end] != MarkupByte.newline, bytes[end] != 0x0D { end += 1 }
    if !MarkupByte.isBlank(bytes[from..<end]) { text += bytes[from..<end] }
    index = end
    return String(decoding: text, as: UTF8.self).withPlainBreaks
  }
}
