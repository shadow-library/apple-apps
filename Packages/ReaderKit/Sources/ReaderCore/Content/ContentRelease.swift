import Foundation
import ShadowStore
import ShadowSync

public enum SpaceRelease: Sendable, Equatable {
  case released(downloads: LocalBlobRelease, covers: LocalBlobRelease)
  /// An import or update into this library was running, so nothing was looked at; the next release frees what it would have.
  case postponed

  public var freedBytes: Int {
    guard case .released(let downloads, let covers) = self else { return 0 }
    return [downloads, covers].reduce(0) { total, release in
      guard case .released(_, let bytes) = release else { return total }
      return total + bytes
    }
  }

  /// Whether downloads are freed by sync rather than here, after its retention.
  public var downloadsAwaitSync: Bool {
    guard case .released(.managedBySync, _) = self else { return false }
    return true
  }
}

/// Removing a download stops its records naming their files; this frees those files on a library that has never joined sync, where no collector ever
/// would. Imports of the library wait while it runs and it waits for none: one running postpones it. A put waits `minimumAge` before it can be freed,
/// for a write that names it outside an import.
public enum ContentRelease {
  public static let minimumAge = Duration.seconds(60)

  public static func releaseUnused(in stores: ReaderStores, olderThan minimumAge: Duration = minimumAge) async throws(ContentWriteError) -> SpaceRelease {
    let gate = ImportGate.Library(stores)
    guard await ImportGate.shared.enterMaintenance(of: gate) else { return .postponed }
    let result: Result<SpaceRelease, ContentWriteError>
    do {
      result = .success(.released(downloads: try await release(.content, in: stores, olderThan: minimumAge), covers: try await release(.main, in: stores, olderThan: minimumAge)))
    } catch {
      result = .failure(error)
    }
    await ImportGate.shared.leaveMaintenance(of: gate)
    return try result.get()
  }

  private static func release(_ store: ReaderStoreKind, in stores: ReaderStores, olderThan minimumAge: Duration) async throws(ContentWriteError) -> LocalBlobRelease {
    do {
      return try await stores.blobs(store).releaseUnnamed(olderThan: minimumAge)
    } catch {
      throw .blob(error)
    }
  }
}
