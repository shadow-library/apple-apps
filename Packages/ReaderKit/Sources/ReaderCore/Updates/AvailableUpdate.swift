import Foundation

public struct UpdateChapter: Hashable, Sendable {
  public let id: ChapterID
  public let number: Int
  public let title: String
  public let words: Int
  public let bytes: Int
}

public enum MetadataChange: String, CaseIterable, Hashable, Sendable {
  case title
  case author
  case tags
  case status
  case plannedChapters
  case cover
}

/// The library limit (`ImportLimits`) an update would break; it is known from the manifest alone, so nothing is downloaded for it.
public enum UpdateLimit: Hashable, Sendable, CustomStringConvertible {
  case chapters(count: Int, limit: Int)
  case chapterBytes(ChapterID, bytes: Int, limit: Int)
  case images(count: Int, limit: Int)
  case imageBytes(bytes: Int, limit: Int)
  case totalBytes(bytes: Int, limit: Int)

  public var description: String {
    switch self {
    case .chapters(let count, let limit): "The novel lists \(count) chapters, more than the \(limit) a library keeps."
    case .chapterBytes(_, let bytes, let limit): "A chapter is \(bytes) bytes, more than the \(limit) a library keeps."
    case .images(let count, let limit): "The novel lists \(count) images, more than the \(limit) a library keeps."
    case .imageBytes(let bytes, let limit): "An image is \(bytes) bytes, more than the \(limit) a library keeps."
    case .totalBytes(let bytes, let limit): "The update is \(bytes) bytes, more than the \(limit) one download may bring."
    }
  }
}

/// What bringing one novel up to the catalog's manifest takes, planned against what this device stores. Nothing here is persisted: the manifest it was
/// planned from is the mirror's copy, so the updates list rebuilds the same plan after a relaunch.
public struct AvailableUpdate: Sendable, Equatable, Identifiable {
  public let novel: NovelID
  public let source: UUID
  public let title: String
  public let revision: String
  public let storedRevision: String?
  public let newChapters: [UpdateChapter]
  public let revisedChapters: [UpdateChapter]
  /// Stored chapters the catalog stopped listing in this revision; they stay readable, flagged as no longer in the source.
  public let removedChapters: [UpdateChapter]
  public let unchangedCount: Int
  public let missingImages: Int
  public let bytesToDownload: Int
  public let revisionChanged: Bool
  public let metadataChanges: Set<MetadataChange>
  public let usesNumberIdentity: Bool
  public let isFirstDownload: Bool
  /// Offered only for a first download, never for an update.
  public let bundle: NovelManifest.Bundle?
  /// An update of this novel stopped on this device after its content swap; applying finishes the library's side.
  public let needsSettling: Bool
  /// The stored revision is one this catalog never named, such as a file imported by hand or synced from elsewhere: applying replaces it, so a check
  /// never offers it and only ``UpdateEngine/update(for:from:)`` plans it.
  public let replacesLocalRevision: Bool
  /// Set when the update would break a library limit; applying it fails before anything is downloaded.
  public let limitExceeded: UpdateLimit?

  let manifest: NovelManifest
  let entry: ShardEntry?
  /// Downloads in flight plus what the import stores, which for a bundle is its unpacked content.
  let spaceNeeded: Int

  public var id: NovelID { novel }

  public var hasChanges: Bool {
    isFirstDownload || !newChapters.isEmpty || !revisedChapters.isEmpty || !removedChapters.isEmpty || missingImages > 0 || revisionChanged
      || !metadataChanges.isEmpty || needsSettling
  }
}

public struct AnchorReport: Hashable, Sendable {
  public var exact = 0
  public var moved = 0
  /// Places whose paragraph changed, so the reader falls back to the same fraction of the chapter.
  public var approximate = 0

  public init(exact: Int = 0, moved: Int = 0, approximate: Int = 0) {
    self.exact = exact
    self.moved = moved
    self.approximate = approximate
  }
}

public struct UpdateOutcome: Sendable, Equatable {
  public let novel: NovelID
  public let revision: String
  /// Hand it to `ChapterIndexer.apply(outcome:reads:)`; nil when the novel was already up to date.
  public let imported: ImportOutcome?
  public let requestedFiles: Int
  public let usedBundle: Bool
  public let skippedImages: Int
  /// Reading places and bookmarks in revised chapters, measured against the new text; nothing is rewritten.
  public let anchors: AnchorReport
}

public enum UpdateProgress: Sendable {
  case started(NovelID, files: Int, bytes: Int)
  case downloading(NovelID, received: Int, total: Int)
  case applying(NovelID)
  case applied(UpdateOutcome)
  case failed(NovelID, UpdateError)
}

public struct UpdateFailure: Sendable {
  public let source: UUID
  /// Nil when the whole source could not be checked.
  public let novel: NovelID?
  public let error: UpdateError
}

public struct UpdateCheckReport: Sendable {
  public let available: [AvailableUpdate]
  /// Updates to a revision no earlier check reported: what a notification about new chapters names.
  public let fresh: [AvailableUpdate]
  public let failures: [UpdateFailure]
  public let checkedSources: Set<UUID>
}

public struct UpdateSourceStatus: Sendable, Equatable {
  public let source: UUID
  public let checkedAt: Date?
  /// The updates feed's newest instant at the last check that handled every planned fetch, on the catalog's clock.
  public let checkedThrough: Int64?
  public let failureCode: String?
  public let failedAt: Date?
  public let consecutiveFailures: Int

  public var retryAfter: Date? {
    failedAt.map { UpdatePolicy.retryAfter(failedAt: $0, consecutiveFailures: consecutiveFailures) }
  }
}

public struct UpdateWorkStatus: Sendable, Equatable {
  public let source: UUID
  public let novel: NovelID
  public let failureCode: String?
  public let failedAt: Date?
  /// When this device last brought the novel up to its catalog; it is not synced, so another device's update does not show here.
  public let updatedFromSourceAt: Date?

  public var isNotInCatalog: Bool { failureCode == UpdateError.notInCatalogCode }
}
