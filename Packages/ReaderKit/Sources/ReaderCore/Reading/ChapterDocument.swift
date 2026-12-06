public struct ChapterDocument: Hashable, Sendable {
  public static let empty = ChapterDocument(blocks: [])

  public let blocks: [Block]
  public let paragraphs: [ParagraphIdentity]

  public init(blocks: [Block]) {
    self.blocks = blocks
    var paragraphs = [ParagraphIdentity]()
    for (blockIndex, block) in blocks.enumerated() { Self.collect(block, blockIndex: blockIndex, into: &paragraphs) }
    self.paragraphs = paragraphs
  }

  public var paragraphCount: Int { paragraphs.count }

  public var isEmpty: Bool { blocks.isEmpty }

  private static func collect(_ block: Block, blockIndex: Int, into paragraphs: inout [ParagraphIdentity]) {
    switch block {
    case .heading(_, let runs), .paragraph(let runs): append(runs, blockIndex: blockIndex, into: &paragraphs)
    case .blockquote(let inner): for block in inner { collect(block, blockIndex: blockIndex, into: &paragraphs) }
    case .list(let list): for item in list.items { append(item, blockIndex: blockIndex, into: &paragraphs) }
    case .thematicBreak, .image, .codeBlock: break
    }
  }

  private static func append(_ runs: [InlineRun], blockIndex: Int, into paragraphs: inout [ParagraphIdentity]) {
    let text = ParagraphHash.normalizedText(runs.plainText)
    guard !text.isEmpty else { return }
    paragraphs.append(ParagraphIdentity(index: paragraphs.count, hash: .of(text), blockIndex: blockIndex, characterCount: text.count))
  }
}
