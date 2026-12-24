import Foundation

/// Writes rows as CSV with quotes only where they are needed.
public enum CSVWriter {
  public struct Options: Sendable {
    public var separator = CSVSeparator.comma
    /// Puts an apostrophe before a text that a spreadsheet would run as a formula: one that starts with `=`, `+`, `-`, `@`, a tab or a line break and is no
    /// number. For files that go to other people. The apostrophe is part of the data, so a file meant to be read back is written without.
    public var protectsFormulas = false
    /// Some spreadsheets take a file for UTF-8 only by the mark at its start. `data` writes it, `text` never does.
    public var startsWithMark = true

    public init() {}
  }

  public static func data(_ rows: [[String]], options: Options = Options()) -> Data {
    Data((options.startsWithMark ? "\u{FEFF}" : "").utf8) + Data(text(rows, options: options).utf8)
  }

  /// Lines end in CR and LF, as RFC 4180 asks for.
  public static func text(_ rows: [[String]], options: Options = Options()) -> String {
    let separator = String(decoding: [options.separator.byte], as: UTF8.self)
    var result = ""
    for (index, row) in rows.enumerated() {
      // An empty line would be no record at all, and this first line would be a hint.
      let isLone = row.count == 1 && (row[0].isEmpty || (index == 0 && row[0].lowercased().hasPrefix("sep=")))
      result += row.map { cell($0, options, isQuoted: isLone) }.joined(separator: separator) + "\r\n"
    }
    return result
  }

  private static func cell(_ text: String, _ options: Options, isQuoted: Bool) -> String {
    let text = options.protectsFormulas && isFormula(text) ? "'" + text : text
    let bytes = text.utf8
    let needsQuotes =
      isQuoted || bytes.first == MarkupByte.space || bytes.last == MarkupByte.space || bytes.first == MarkupByte.tab || bytes.starts(with: [0xEF, 0xBB, 0xBF])
      || bytes.contains { $0 == options.separator.byte || $0 == UInt8(ascii: "\"") || $0 == MarkupByte.newline || $0 == 0x0D }
    return needsQuotes ? "\"" + text.replacingSigns { $0 == UInt8(ascii: "\"") ? "\"\"" : nil } + "\"" : text
  }

  private static func isFormula(_ text: String) -> Bool {
    guard let first = text.utf8.first else { return false }
    switch first {
    case UInt8(ascii: "="), UInt8(ascii: "@"), MarkupByte.tab, 0x0D, MarkupByte.newline: return true
    // A number, an amount or a phone number is only shown.
    case UInt8(ascii: "+"), UInt8(ascii: "-"):
      return !text.utf8.dropFirst().allSatisfy { MarkupByte.isDigit($0) || $0 == MarkupByte.space || $0 == UInt8(ascii: ".") || $0 == UInt8(ascii: ",") }
    default: return false
    }
  }
}
