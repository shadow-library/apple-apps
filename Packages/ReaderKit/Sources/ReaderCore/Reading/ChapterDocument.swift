import Foundation
import ShadowReading

public struct ChapterDocument: Hashable, Sendable {
  public static let empty = ChapterDocument(blocks: [])

  public let blocks: [Block]
  public let paragraphs: [ParagraphIdentity]

  public init(blocks: [Block]) {
    self.blocks = blocks
    var paragraphs = [ParagraphIdentity]()
    for (blockIndex, block) in blocks.enumerated() {
      for text in block.paragraphTexts.map(ParagraphHash.normalizedText) where !text.isEmpty {
        paragraphs.append(ParagraphIdentity(index: paragraphs.count, hash: .of(text), blockIndex: blockIndex, characterCount: text.count))
      }
    }
    self.paragraphs = paragraphs
  }

  public var paragraphCount: Int { paragraphs.count }

  public var isEmpty: Bool { blocks.isEmpty }

  /// The normalized text of every entry in `paragraphs`, in the same order.
  public var paragraphTexts: [String] { blocks.flatMap(\.paragraphTexts).map(ParagraphHash.normalizedText).filter { !$0.isEmpty } }
}

extension MarkdownParser {
  public func chapter(_ markdown: String) throws(MarkdownError) -> ChapterDocument {
    ChapterDocument(blocks: try parse(markdown))
  }

  public func chapter(data: Data) throws(MarkdownError) -> ChapterDocument {
    ChapterDocument(blocks: try parse(data: data))
  }
}
