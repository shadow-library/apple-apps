import Foundation

public enum UpdateActivity: Sendable, Equatable {
  case preparing
  case downloading(received: Int, total: Int)
  case applying

  var phase: Int {
    switch self {
    case .preparing: 0
    case .downloading: 1
    case .applying: 2
    }
  }
}

public enum UpdateItemState: Sendable, Equatable {
  /// Followed but with nothing stored here: checks skip it, and ``UpdateEngine/update(for:from:)`` plans its first download.
  case notDownloaded
  /// Stored here but not yet compared with the catalog's manifest, as after sync brought it or it was followed again; the next check fetches it.
  case notChecked
  case upToDate
  case available(AvailableUpdate)
  /// The update would break a library limit, so it is never downloaded.
  case tooLarge(AvailableUpdate, UpdateLimit)
  /// The stored revision is one this catalog never named, as when a file was imported or the feed no longer lists the novel and this device never saw
  /// the revision: it is never replaced on its own (only a newer change in the feed counts), and ``UpdateEngine/update(for:from:)`` plans replacing it.
  case localRevision
  case updating(UpdateActivity)
  case notInCatalog
  case sourceRemoved
}

public struct UpdateItemFailure: Sendable, Equatable {
  public let code: String
  public let at: Date?
}

public struct UpdatesListItem: Sendable, Equatable, Identifiable {
  public let novel: NovelID
  public let source: UUID
  public let title: String
  public let state: UpdateItemState
  /// The last check or update of this novel that failed here, kept beside an update still waiting.
  public let failure: UpdateItemFailure?
  public let lastCheckedAt: Date?
  public let updatedFromSourceAt: Date?

  public var id: NovelID { novel }

  public var update: AvailableUpdate? {
    switch state {
    case .available(let update), .tooLarge(let update, _): update
    default: nil
    }
  }

  public var newChapters: Int { update?.newChapters.count ?? 0 }
  public var revisedChapters: Int { update?.revisedChapters.count ?? 0 }
  public var removedChapters: Int { update?.removedChapters.count ?? 0 }
  public var bytesToDownload: Int { update?.bytesToDownload ?? 0 }
}

public struct UpdatesListSource: Sendable, Equatable, Identifiable {
  public let source: UUID
  public let name: String
  public let followed: Int
  public let checkedAt: Date?
  public let failureCode: String?
  public let failedAt: Date?
  /// When an automatic check may try a source that failed again.
  public let retryAfter: Date?

  public var id: UUID { source }
}

/// Every followed novel with what this device knows about its updates, built from the stores and the mirror without asking any catalog.
public struct UpdatesList: Sendable, Equatable {
  public let items: [UpdatesListItem]
  public let sources: [UpdatesListSource]

  public static let empty = UpdatesList(items: [], sources: [])

  public var available: [AvailableUpdate] {
    items.compactMap { item in
      guard case .available(let update) = item.state else { return nil }
      return update
    }
  }

  public var bytesToDownload: Int { available.reduce(0) { $0 + $1.bytesToDownload } }
}
