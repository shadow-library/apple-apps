import Foundation

/// A title and author filter: every word of the text must appear in one or the other, folded the way library search folds (case, diacritics and width).
public struct WorkTextMatch: Hashable, Sendable {
  public let terms: [String]

  public init(_ text: String) {
    terms = text.split(whereSeparator: \.isWhitespace).map(String.init)
  }

  public var isEmpty: Bool { terms.isEmpty }

  public func matches(title: String, author: String?) -> Bool {
    let fields = [title, author].compactMap { $0 }
    return terms.allSatisfy { term in fields.contains { SearchFolding.contains($0, term) } }
  }

  public func matches(_ work: WorkRecord) -> Bool {
    matches(title: work.title, author: work.author)
  }
}

extension LibraryList {
  public func works(matching match: WorkTextMatch) -> LibraryList {
    guard !match.isEmpty else { return self }
    return LibraryList(items: items.filter { match.matches($0.work) })
  }
}
