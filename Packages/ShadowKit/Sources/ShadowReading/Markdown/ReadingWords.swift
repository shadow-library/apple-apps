import Foundation

/// The words a reader reads: the text of tables and panels counts, their markup, images and captions do not.
public enum ReadingWords {
  public static func count(in markdown: String) -> Int {
    guard let blocks = try? MarkdownParser().parse(markdown) else { return words(in: markdown) }
    return blocks.reduce(0) { $0 + count(in: $1) }
  }

  private static func count(in block: Block) -> Int {
    if case .codeBlock(_, let text) = block { return words(in: text) }
    return block.paragraphTexts.reduce(0) { $0 + words(in: $1) }
  }

  private static func words(in text: String) -> Int {
    text.split(whereSeparator: \.isWhitespace).filter { $0.contains { $0.isLetter || $0.isNumber } }.count
  }
}
