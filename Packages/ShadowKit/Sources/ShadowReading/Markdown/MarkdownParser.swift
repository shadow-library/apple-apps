import Foundation

public struct MarkdownParser: Sendable {
  public static let defaultByteLimit = 2 * 1_024 * 1_024

  public let byteLimit: Int
  public let localImageIDs: Set<String>
  public let keepsLineBreaks: Bool

  public init(localImageIDs: Set<String> = [], byteLimit: Int = MarkdownParser.defaultByteLimit, keepsLineBreaks: Bool = false) {
    self.localImageIDs = localImageIDs
    self.byteLimit = byteLimit
    self.keepsLineBreaks = keepsLineBreaks
  }

  public func parse(_ markdown: String) throws(MarkdownError) -> [Block] {
    let bytes = markdown.utf8.count
    guard bytes <= byteLimit else { throw .tooLarge(bytes: bytes, limit: byteLimit) }
    let lines = Self.lines(of: markdown)
    let parser = BlockParser(localImageIDs: localImageIDs, footnotes: BlockParser.footnoteNumbers(in: lines), keepsLineBreaks: keepsLineBreaks)
    let blocks = parser.blocks(from: lines, depth: 0)
    return blocks.filter { !$0.isFootnote } + blocks.filter(\.isFootnote)
  }

  public func parse(data: Data) throws(MarkdownError) -> [Block] {
    guard data.count <= byteLimit else { throw .tooLarge(bytes: data.count, limit: byteLimit) }
    guard let text = String(data: data, encoding: .utf8) else { throw .notUTF8 }
    return try parse(text)
  }

  static func lines(of markdown: String) -> [String] {
    var scalars = String.UnicodeScalarView()
    var previousWasCarriageReturn = false
    for scalar in markdown.unicodeScalars {
      defer { previousWasCarriageReturn = scalar == "\r" }
      switch scalar {
      case "\u{FEFF}": continue
      case "\r": scalars.append("\n")
      case "\n": if !previousWasCarriageReturn { scalars.append("\n") }
      case "\u{2028}", "\u{2029}", "\u{0085}": scalars.append("\n")
      default: scalars.append(scalar)
      }
    }
    return String(scalars).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
  }
}
