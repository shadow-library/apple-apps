import Foundation

public struct IndexableChapter: Sendable, Equatable {
  public let chapter: ChapterID
  public let sha256: ContentDigest
  public let markdown: String

  public init(chapter: ChapterID, sha256: ContentDigest, markdown: String) {
    self.chapter = chapter
    self.sha256 = sha256
    self.markdown = markdown
  }
}

struct IndexedParagraph: Sendable, Equatable {
  let identity: ParagraphIdentity
  let text: String
}

struct PreparedChapter: Sendable, Equatable {
  let novel: NovelID
  let chapter: ChapterID
  let sha256: ContentDigest
  let paragraphs: [IndexedParagraph]
}

enum ParagraphTexts {
  static func prepare(_ chapter: IndexableChapter, of novel: NovelID) throws(SearchIndexError) -> PreparedChapter? {
    guard ContentDigest.of(Data(chapter.markdown.utf8)) == chapter.sha256 else { throw .digestMismatch(chapter.chapter) }
    guard let document = try? MarkdownParser().parse(chapter.markdown) else { return nil }
    let texts = texts(of: document)
    let paragraphs = try pair(document.paragraphs, texts, chapter: chapter.chapter)
    return PreparedChapter(novel: novel, chapter: chapter.chapter, sha256: chapter.sha256, paragraphs: paragraphs)
  }

  static func pair(_ identities: [ParagraphIdentity], _ texts: [String], chapter: ChapterID) throws(SearchIndexError) -> [IndexedParagraph] {
    guard texts.count == identities.count, zip(identities, texts).allSatisfy({ ParagraphHash.of($1) == $0.hash }) else { throw .paragraphMismatch(chapter) }
    return zip(identities, texts).map { IndexedParagraph(identity: $0, text: $1) }
  }

  static func texts(of document: ChapterDocument) -> [String] {
    var texts = [String]()
    for block in document.blocks { collect(block, into: &texts) }
    return texts
  }

  private static func collect(_ block: Block, into texts: inout [String]) {
    switch block {
    case .heading(_, let runs), .paragraph(let runs): append(runs, into: &texts)
    case .blockquote(let inner): for block in inner { collect(block, into: &texts) }
    case .list(let list): for item in list.items { append(item, into: &texts) }
    case .thematicBreak, .image, .codeBlock: break
    }
  }

  private static func append(_ runs: [InlineRun], into texts: inout [String]) {
    let text = ParagraphHash.normalizedText(runs.plainText)
    guard !text.isEmpty else { return }
    texts.append(text)
  }
}
