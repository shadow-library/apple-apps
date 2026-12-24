import FolioCore
import Foundation
import Observation
import ShadowAppShell
import ShadowSyncRuntime

/// One look through the workspace and what was done about it, for the page that shows both.
@MainActor
@Observable
final class WorkspaceCheckup {
  enum Work: Equatable {
    case checking, repairing
  }

  private(set) var work: Work?
  private(set) var report: HealthReport?
  private(set) var repair: RepairReport?
  private(set) var failure: PresentedError?
  @ObservationIgnored private let workspace: FolioWorkspace

  init(workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  func check() async {
    await run(.checking) {
      repair = nil
      report = try await WorkspaceHealth(workspace).check()
    }
  }

  /// Reads every page again to build the index, and gives pages that have lost their place a new one, in a folder of their own.
  func mend(folderTitle: String) async {
    await run(.repairing) {
      repair = try await WorkspaceHealth(workspace).repair(folderTitle: folderTitle)
      report = try await WorkspaceHealth(workspace).check()
    }
  }

  private func run(_ work: Work, _ body: () async throws -> Void) async {
    guard self.work == nil else { return }
    self.work = work
    defer { self.work = nil }
    failure = nil
    do {
      try await body()
    } catch {
      failure = FolioErrors.presented(error)
    }
  }

  /// While pages are still on their way, one whose parent has not come yet looks lost. Moving it then would move it on every device.
  nonisolated static func mayMend(during status: SyncStatus) -> Bool {
    switch status {
    case .off, .upToDate: true
    case .syncing: false
    case .attentionNeeded(let reason):
      switch reason.stops {
      case .uploads, .nothing: true
      case .everything, .downloads: false
      }
    }
  }
}
