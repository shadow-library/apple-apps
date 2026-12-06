public struct StoredChapter: Equatable, Sendable {
  public let id: String?
  public let number: Int
  public let sha256: String

  public init(id: String?, number: Int, sha256: String) {
    self.id = id
    self.number = number
    self.sha256 = sha256
  }
}

public struct IncomingChapter: Equatable, Sendable {
  public let id: String?
  public let number: Int
  public let sha256: String?
  public let bytes: Int

  public init(id: String?, number: Int, sha256: String?, bytes: Int) {
    self.id = id
    self.number = number
    self.sha256 = sha256
    self.bytes = bytes
  }
}

public enum ChapterChange: Equatable, Sendable {
  case new
  case changed
  case removed
  case same
}

public struct ChapterDiff: Equatable, Sendable {
  public let change: ChapterChange
  public let incoming: IncomingChapter?
  public let stored: StoredChapter?
  public let matchedByNumber: Bool

  public var isRenumbered: Bool {
    guard let incoming, let stored else { return false }
    return incoming.number != stored.number
  }

  public init(change: ChapterChange, incoming: IncomingChapter?, stored: StoredChapter?, matchedByNumber: Bool = false) {
    self.change = change
    self.incoming = incoming
    self.stored = stored
    self.matchedByNumber = matchedByNumber
  }
}

public struct ManifestDiff: Equatable, Sendable {
  public let chapters: [ChapterDiff]
  public let usesNumberIdentity: Bool

  public var newCount: Int { count(.new) }
  public var changedCount: Int { count(.changed) }
  public var removedCount: Int { count(.removed) }
  public var sameCount: Int { count(.same) }
  public var renumberedCount: Int { chapters.filter(\.isRenumbered).count }
  public var unverifiedCount: Int { chapters.filter { $0.incoming != nil && $0.incoming?.sha256 == nil }.count }
  public var hasChanges: Bool { newCount + changedCount + removedCount > 0 }

  public var bytesToStore: Int {
    chapters.filter { $0.change == .new || $0.change == .changed }.reduce(0) { $0 + ($1.incoming?.bytes ?? 0) }
  }

  public init(incoming: [IncomingChapter], stored: [StoredChapter]) {
    var byID = [String: Int]()
    var byNumber = [Int: Int]()
    for (index, chapter) in stored.enumerated() {
      if let id = chapter.id, byID[id] == nil { byID[id] = index }
      if byNumber[chapter.number] == nil { byNumber[chapter.number] = index }
    }

    var matches = [Int: (index: Int, byNumber: Bool)]()
    var claimed = Set<Int>()
    for (position, chapter) in incoming.enumerated() {
      guard let id = chapter.id, let index = byID[id], !claimed.contains(index) else { continue }
      matches[position] = (index, false)
      claimed.insert(index)
    }
    for (position, chapter) in incoming.enumerated() where matches[position] == nil {
      guard let index = byNumber[chapter.number], !claimed.contains(index), chapter.id == nil || stored[index].id == nil else { continue }
      matches[position] = (index, true)
      claimed.insert(index)
    }

    var diffs = [ChapterDiff]()
    var numberIdentity = false
    for (position, chapter) in incoming.enumerated() {
      numberIdentity = numberIdentity || chapter.id == nil
      guard let match = matches[position] else {
        diffs.append(ChapterDiff(change: .new, incoming: chapter, stored: nil))
        continue
      }
      numberIdentity = numberIdentity || match.byNumber
      let previous = stored[match.index]
      let same = chapter.sha256?.lowercased() == previous.sha256.lowercased()
      diffs.append(ChapterDiff(change: same ? .same : .changed, incoming: chapter, stored: previous, matchedByNumber: match.byNumber))
    }
    for (index, chapter) in stored.enumerated() where !claimed.contains(index) {
      diffs.append(ChapterDiff(change: .removed, incoming: nil, stored: chapter))
    }
    chapters = diffs
    usesNumberIdentity = numberIdentity
  }

  public init(manifest: ReadingManifest, stored: [StoredChapter], sizes: [String: Int]) {
    let incoming = manifest.chapters.map { IncomingChapter(id: $0.id, number: $0.number, sha256: $0.sha256, bytes: sizes[$0.file] ?? 0) }
    self.init(incoming: incoming, stored: stored)
  }

  private func count(_ change: ChapterChange) -> Int {
    chapters.filter { $0.change == change }.count
  }
}
