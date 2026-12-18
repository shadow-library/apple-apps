import AccrueCore
import Foundation
import Observation
import ShadowAppShell
import ShadowStore
import ShadowSyncRuntime

/// "Restore from an Export" (the owner's decision: only into an empty vault, never a merge or a replacement). It is offered while the store is
/// empty and sync has settled: inert in this process, known to be off (no location attached and none attached automatically), or up to date with
/// storage that brought nothing, so the storage holds none of this vault's data; before sync has looked, or while it cannot run here, nothing is
/// offered. Picking an archive reads and checks all of it and shows what it holds; nothing is written before the owner confirms, and the restore
/// checks both again then. Once it is in, onboarding gives way to the app on its own.
@MainActor
@Observable
final class RestoreModel {
  enum Stage: Equatable {
    case idle
    case reading
    case confirming(AccrueRestorePreview)
    case restoring
    case failed(PresentedError)
  }

  private(set) var stage = Stage.idle
  private(set) var isEmpty = false
  private(set) var isSyncSettled = false
  var isPicking = false
  /// Asked when the offer is read and again when the owner confirms; the view sets it from this window's `SyncRuntimes`.
  var syncSettled: @MainActor () async -> Bool = { false }

  private let store: VaultStore
  private let restores: AccrueRestores

  init(context: AccrueScreenContext, restores: AccrueRestores = .live) {
    store = context.store
    self.restores = restores
  }

  var isOffered: Bool { isEmpty && isSyncSettled }

  var isPresentingConfirmation: Bool {
    switch stage {
    case .confirming, .restoring, .failed: true
    case .idle, .reading: false
    }
  }

  /// `.off` is also the status before the primary runtime has looked at its location, so it counts only with the phase that says none is attached.
  nonisolated static func syncAllows(_ status: SyncStatus, phase: SyncPhase?) -> Bool {
    switch status {
    case .upToDate: true
    case .off: phase == .detached
    case .syncing, .attentionNeeded: false
    }
  }

  /// Inert sync brings nothing. Otherwise, until the primary runtime has finished its launch run, or with no runtime because sync cannot run here (a
  /// saved location it cannot read may still hold this vault), nothing says the storage is empty.
  static func settled(_ sync: SyncRuntimes?) async -> Bool {
    guard let sync else { return false }
    if sync.isInert { return true }
    guard sync.hasStarted, let runtime = sync.runtime else { return false }
    return syncAllows(sync.status, phase: await runtime.currentPhase)
  }

  /// A read that fails offers nothing.
  func refresh() async {
    isSyncSettled = await syncSettled()
    isEmpty = (try? await AccrueRestore.isEmpty(store)) == true
  }

  func picked(_ result: Result<URL, any Error>) async {
    guard case .success(let url) = result else { return }
    guard stage == .idle || isFailed else { return }
    stage = .reading
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    do {
      stage = .confirming(try await AccrueImporter.read(url, into: restores))
    } catch {
      stage = .failed(DataCopy.importFailure(error))
    }
  }

  /// True once the vault holds the export; the files read from the archive go either way.
  @discardableResult
  func confirm() async -> Bool {
    guard case .confirming(let preview) = stage else { return false }
    stage = .restoring
    defer { restores.clear() }
    guard await syncSettled() else {
      stage = .failed(DataCopy.importFailure(.syncUnsettled))
      return false
    }
    do {
      try await AccrueRestore.restore(preview.contents, into: store)
      stage = .idle
      await refresh()
      return true
    } catch {
      stage = .failed(DataCopy.restoreFailure(error))
      await refresh()
      return false
    }
  }

  func cancel() {
    guard stage != .restoring else { return }
    restores.clear()
    stage = .idle
  }

  private var isFailed: Bool {
    guard case .failed = stage else { return false }
    return true
  }
}
