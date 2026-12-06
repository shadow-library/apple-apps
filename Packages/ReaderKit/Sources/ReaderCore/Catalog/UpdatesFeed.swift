import Foundation

/// `updates.json`: a JSON array of the catalog's most recent changes, newest or oldest first in any order, holding at most ``capacity`` of them.
public struct UpdatesFeed: Codable, Equatable, Sendable {
  public static let capacity = 500
  static let clockSlackMillis: Int64 = 24 * 60 * 60 * 1_000

  public struct Change: Codable, Equatable, Sendable {
    public let id: NovelID
    public let revision: String
    public let chapters: Int
    public let atMillis: Int64

    public init(id: NovelID, revision: String, chapters: Int, atMillis: Int64) {
      self.id = id
      self.revision = revision
      self.chapters = chapters
      self.atMillis = atMillis
    }

    private enum CodingKeys: String, CodingKey {
      case id, revision, chapters, at
    }

    public init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      id = try container.novelID(.id)
      revision = try container.revision(.revision)
      chapters = try container.count(.chapters, maximum: CatalogLimits.chaptersPerNovel)
      atMillis = try container.instant(.at)
    }

    public func encode(to encoder: any Encoder) throws {
      var container = encoder.container(keyedBy: CodingKeys.self)
      try container.encode(id.text, forKey: .id)
      try container.encode(revision, forKey: .revision)
      try container.encode(chapters, forKey: .chapters)
      try container.encodeInstant(atMillis, forKey: .at)
    }
  }

  public let changes: [Change]
  /// Every element the file lists, readable or not.
  public let listed: Int

  public init(changes: [Change], listed: Int? = nil) {
    self.changes = changes
    self.listed = max(listed ?? changes.count, changes.count)
  }

  public init(from decoder: any Decoder) throws {
    let elements = try decoder.singleValueContainer().decode([LenientElement<Change>].self)
    guard elements.count <= CatalogLimits.updates else { throw ContractViolation(reason: "it lists more than \(CatalogLimits.updates) changes") }
    changes = elements.compactMap(\.value)
    listed = elements.count
  }

  /// Unreadable changes are written back as nulls, so the mirror's copy keeps the count the catalog listed.
  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(changes.map(Optional.some) + Array(repeating: nil, count: listed - changes.count))
  }

  public static func decode(_ data: Data) throws(CatalogError) -> UpdatesFeed {
    try CatalogJSON.decode(UpdatesFeed.self, from: data, document: .updates, maximumBytes: CatalogLimits.updatesBytes)
  }

  /// The newest change no later than a day after the index was published, so one stamped in the future cannot move a check past changes still to come.
  public func newestMillis(publishedAt indexUpdatedAtMillis: Int64) -> Int64? {
    let limit = indexUpdatedAtMillis + Self.clockSlackMillis
    return changes.map(\.atMillis).filter { $0 <= limit }.max()
  }

  /// Whether every change after `checkedThrough` (the feed's newest instant at the last completed check, on the catalog's clock) is still listed: a feed
  /// short of its capacity holds every change, a full one only what is strictly newer than its oldest change. A first check is never covered, nor is one
  /// against a feed with a change this version cannot read, which may name a followed novel.
  public func covers(since checkedThrough: Int64?) -> Bool {
    guard let checkedThrough, listed == changes.count else { return false }
    guard listed >= Self.capacity else { return true }
    guard let oldest = changes.map(\.atMillis).min() else { return false }
    return oldest < checkedThrough
  }

  public func latestRevisions() -> [NovelID: Change] {
    var latest = [NovelID: Change]()
    for change in changes where latest[change.id].map({ change.atMillis >= $0.atMillis }) ?? true { latest[change.id] = change }
    return latest
  }
}
