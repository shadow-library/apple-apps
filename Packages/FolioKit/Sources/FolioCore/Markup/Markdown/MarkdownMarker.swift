/// The HTML comments our writer leaves where Markdown has no word for something. Every other program ignores them, and our reader builds the blocks from them again.
struct MarkdownMarker: Hashable {
  enum Name: String {
    case columns
    case column
    /// What follows is nested in the block before.
    case nested
    case contents
    /// The color and icon of the callout that follows, where they are not those of its kind.
    case callout
    /// The paragraph is a bookmark, not a line with a link.
    case bookmark
    /// The paragraph is a line of text, not a link block or a file.
    case text
  }

  let name: Name
  var isEnd = false
  var arguments = [String]()

  var text: String { "<!-- \(isEnd ? "/" : "")folio:" + ([name.rawValue] + arguments).joined(separator: " ") + " -->" }

  /// The marker a stretch of bytes consists of.
  static func read(_ bytes: ArraySlice<UInt8>) -> MarkdownMarker? {
    let line = MarkupByte.trimmed(bytes)
    guard line.count > 14, line.starts(with: "<!-- ".utf8), line.reversed().starts(with: ">-- ".utf8) else { return nil }
    var words = String(decoding: line.dropFirst(5).dropLast(4), as: UTF8.self).split(separator: " ").map(String.init)
    guard var first = words.first, !words.contains(where: { $0.contains("--") }) else { return nil }
    let isEnd = first.hasPrefix("/")
    if isEnd { first.removeFirst() }
    guard first.hasPrefix("folio:"), let name = Name(rawValue: String(first.dropFirst(6))) else { return nil }
    words.removeFirst()
    return MarkdownMarker(name: name, isEnd: isEnd, arguments: words)
  }

  /// Cuts a marker off the end of a paragraph.
  static func cutSuffix(of bytes: inout [UInt8]) -> MarkdownMarker? {
    guard bytes.last == UInt8(ascii: ">"), let start = bytes.lastIndex(of: UInt8(ascii: "<")), start == 0 || bytes[start - 1] != MarkupByte.backslash,
      let marker = read(bytes[start...])
    else { return nil }
    bytes.removeSubrange(start...)
    while let last = bytes.last, MarkupByte.isWhitespace(last) { bytes.removeLast() }
    return marker
  }
}
