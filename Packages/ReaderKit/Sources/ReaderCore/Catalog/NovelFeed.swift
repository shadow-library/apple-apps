import Foundation
import ShadowReading

/// What bringing a followed novel up to its catalog manifest takes: the chapter files to fetch (new and changed, in manifest order), the stored
/// chapters the catalog no longer lists (kept locally and flagged), and the images whose content is not stored yet.
public struct UpdatePlan: Equatable, Sendable {
  public let novel: NovelID
  public let revision: String
  public let diff: ManifestDiff
  public let downloads: [NovelManifest.Chapter]
  public let removed: [StoredChapter]
  public let images: [NovelManifest.Image]
  /// Offered only for a first download; an update fetches only the chapters the diff names.
  public let bundle: NovelManifest.Bundle?
  /// The catalog's revision differs from the one stored, even when no chapter did (a metadata-only change), so the new revision is to be recorded.
  public let revisionChanged: Bool

  public var bytesToDownload: Int { downloads.reduce(0) { $0 + $1.bytes } }
  public var usesNumberIdentity: Bool { diff.usesNumberIdentity }
  public var isUpToDate: Bool { !diff.hasChanges && images.isEmpty }
}

public enum NovelFeed {
  public static func plan(
    stored: [StoredChapter], storedRevision: String? = nil, storedImages: Set<ContentDigest> = [], manifest: NovelManifest
  ) -> UpdatePlan {
    let incoming = manifest.chapters.map { IncomingChapter(id: $0.id.text, number: $0.number, sha256: $0.sha256.hex, bytes: $0.bytes) }
    let diff = ManifestDiff(incoming: incoming, stored: stored)
    var changes = [String: ChapterChange]()
    for chapter in diff.chapters { if let id = chapter.incoming?.id { changes[id] = chapter.change } }
    let downloads = manifest.chapters.filter { changes[$0.id.text] == .new || changes[$0.id.text] == .changed }
    let removed = diff.chapters.compactMap { $0.change == .removed ? $0.stored : nil }
    var seen = storedImages
    let images = manifest.images.filter { seen.insert($0.sha256).inserted }
    return UpdatePlan(
      novel: manifest.id, revision: manifest.revision, diff: diff, downloads: downloads, removed: removed, images: images,
      bundle: stored.isEmpty ? manifest.bundle : nil, revisionChanged: storedRevision != manifest.revision)
  }
}

public struct FollowedNovel: Equatable, Sendable {
  public let id: NovelID
  /// The revision stored on this device; nil before the first download.
  public let revision: String?

  public init(id: NovelID, revision: String?) {
    self.id = id
    self.revision = revision
  }
}

public struct UpdatesDecision: Equatable, Sendable {
  /// Followed novels whose manifest must be fetched (conditionally): changed in the feed, never downloaded, or beyond what the feed covers.
  public let fetch: [NovelID]
  public let upToDate: [NovelID]
  public let feedCoversCheck: Bool
  /// What to record as the check's `checkedThrough` once every fetch above has been handled.
  public let checkedThrough: Int64?
}

public enum UpdatesCheck {
  /// `checkedThrough` is the feed's newest instant at the last completed check, on the catalog's clock, never this device's; `indexUpdatedAtMillis` is
  /// the index's `updatedAt`, beyond which a change's instant is not believed.
  public static func changed(followed: [FollowedNovel], feed: UpdatesFeed?, checkedThrough: Int64?, indexUpdatedAtMillis: Int64) -> UpdatesDecision {
    let newest = feed?.newestMillis(publishedAt: indexUpdatedAtMillis)
    let through = [newest, checkedThrough].compactMap { $0 }.max()
    guard let feed, feed.covers(since: checkedThrough) else {
      return UpdatesDecision(fetch: followed.map(\.id), upToDate: [], feedCoversCheck: false, checkedThrough: through)
    }
    let latest = feed.latestRevisions()
    var fetch = [NovelID]()
    var upToDate = [NovelID]()
    for novel in followed {
      guard let revision = novel.revision else {
        fetch.append(novel.id)
        continue
      }
      if let change = latest[novel.id], change.revision != revision { fetch.append(novel.id) } else { upToDate.append(novel.id) }
    }
    return UpdatesDecision(fetch: fetch, upToDate: upToDate, feedCoversCheck: true, checkedThrough: through)
  }
}
