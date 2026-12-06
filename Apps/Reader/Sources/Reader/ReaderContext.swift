import Foundation
import ReaderCore

nonisolated protocol ReadingProgressSink: Sendable {
  func record(_ position: ReadingPosition, at time: TimeInterval) async throws(LibraryError)
  func flush() async throws(LibraryError)
}

nonisolated struct RecorderProgressSink: ReadingProgressSink {
  let recorder: ProgressRecorder

  func record(_ position: ReadingPosition, at time: TimeInterval) async throws(LibraryError) {
    try await recorder.record(position: position, at: time)
  }

  func flush() async throws(LibraryError) {
    try await recorder.flush()
  }
}

struct ReaderContext {
  let library: ReaderLibrary
  let content: ContentReads
  let preferences: ReaderPreferences
  let clock: LibraryClock
  let policy: ProgressPolicy
  let progress: (NovelID) -> any ReadingProgressSink

  init(
    library: ReaderLibrary, content: ContentReads, preferences: ReaderPreferences, clock: @escaping LibraryClock = { Date() }, policy: ProgressPolicy = .standard,
    progress: ((NovelID) -> any ReadingProgressSink)? = nil
  ) {
    self.library = library
    self.content = content
    self.preferences = preferences
    self.clock = clock
    self.policy = policy
    self.progress = progress ?? { RecorderProgressSink(recorder: library.recorder(for: $0)) }
  }
}

nonisolated struct ReaderRequest: Hashable, Identifiable, Codable, Sendable {
  let id: UUID
  let novel: NovelID
  let anchor: ReadingAnchor?
  let highlight: String?

  init(novel: NovelID, anchor: ReadingAnchor? = nil, highlight: String? = nil, id: UUID = UUID()) {
    self.id = id
    self.novel = novel
    self.anchor = anchor
    let trimmed = highlight?.trimmingCharacters(in: .whitespacesAndNewlines)
    self.highlight = trimmed?.isEmpty == false ? trimmed : nil
  }

  init(hit: PassageHit, in novel: NovelID, query: String) {
    self.init(novel: novel, anchor: hit.target, highlight: query)
  }

  private enum CodingKeys: String, CodingKey {
    case id, novel, chapter, millionths, paragraphIndex, paragraphHash, highlight
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    guard let novel = NovelID(try container.decode(String.self, forKey: .novel)) else {
      throw DecodingError.dataCorruptedError(forKey: .novel, in: container, debugDescription: "not a novel id")
    }
    var anchor: ReadingAnchor?
    if let chapterText = try container.decodeIfPresent(String.self, forKey: .chapter), let chapter = ChapterID(chapterText) {
      let millionths = try container.decodeIfPresent(Int.self, forKey: .millionths) ?? 0
      let hash = try container.decodeIfPresent(String.self, forKey: .paragraphHash).flatMap(ParagraphHash.init)
      anchor = ReadingAnchor(
        chapter: chapter, fraction: ReadingFraction(millionths: millionths) ?? .start, paragraphIndex: try container.decodeIfPresent(Int.self, forKey: .paragraphIndex) ?? 0,
        paragraphHash: hash)
    }
    self.init(novel: novel, anchor: anchor, highlight: try container.decodeIfPresent(String.self, forKey: .highlight), id: try container.decode(UUID.self, forKey: .id))
  }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(id, forKey: .id)
    try container.encode(novel.text, forKey: .novel)
    try container.encodeIfPresent(anchor?.chapter.text, forKey: .chapter)
    try container.encodeIfPresent(anchor?.fraction.millionths, forKey: .millionths)
    try container.encodeIfPresent(anchor?.paragraphIndex, forKey: .paragraphIndex)
    try container.encodeIfPresent(anchor?.paragraphHash?.hex, forKey: .paragraphHash)
    try container.encodeIfPresent(highlight, forKey: .highlight)
  }
}
