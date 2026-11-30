import Foundation

enum CompactStop: Hashable, Sendable {
  case section(NovelSection)
  case pending
}

struct CompactNovel: Hashable, Sendable {
  let novel: UUID
}
