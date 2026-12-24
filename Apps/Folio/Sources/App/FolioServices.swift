import FolioCore
import Foundation
import Observation
import ShadowAppShell

/// What every window of one open workspace shares, made once when it opens. A workspace opened in its place gets new services, and the windows rebuild.
@MainActor
@Observable
final class FolioServices {
  let workspace: FolioWorkspace
  let sync: SyncRuntimes
  let attachments: AttachmentStore
  /// Choices about this device, never synced.
  let defaults: UserDefaults
  /// One editor for each open page, whichever windows show it.
  let editors: PageEditors
  let upkeep: UpkeepRunner
  let day: DayClock
  /// The sidebar's tree, the tags and what menus need to know at once, read once for all windows.
  let library: WorkspaceLibrary
  /// Set right before a window is opened on something that was found, for that window to take. The place alone is what tells a window from another, so it cannot
  /// hold where on the place to go.
  var arrival: WindowArrival?
  let backups: AutomaticBackups
  let downloads: FileDownloads
  /// The first start, at the same page in every window.
  @ObservationIgnored private(set) lazy var onboarding = OnboardingModel(workspace: workspace, sync: .live(sync))

  init(workspace: FolioWorkspace, sync: SyncRuntimes, defaults: UserDefaults) {
    self.workspace = workspace
    self.sync = sync
    self.defaults = defaults
    let fetch: AttachmentStore.Fetch = { blob in try await AttachmentStore.fetch(blob, through: sync) }
    attachments = AttachmentStore(workspace: workspace, fetch: fetch)
    editors = PageEditors(workspace: workspace, fetch: fetch)
    upkeep = UpkeepRunner(workspace: workspace) {
      switch await sync.freshness() {
      case .behind: nil
      case .current(let isTimeTrusted): isTimeTrusted ? .trusted : .device
      }
    }
    day = DayClock(workspace: workspace)
    library = WorkspaceLibrary(workspace: workspace, defaults: defaults)
    backups = AutomaticBackups(workspace: workspace, defaults: defaults)
    downloads = FileDownloads(workspace: workspace, attachments: attachments)
  }

  func start() {
    day.start { [upkeep] in upkeep.runIfDue() }
    upkeep.start()
    library.start()
    backups.start()
  }

  func stop() async {
    day.stop()
    upkeep.stop()
    library.stop()
    await backups.stopWriting()
    downloads.stop()
    await editors.close()
  }
}

/// Where on its place a window that is being opened goes.
nonisolated struct WindowArrival: Equatable {
  let place: FolioPlace
  let focus: FolioNavigator.BlockFocus
}

/// Keeps the services beside the vault they belong to, outside any view, since a silent push can open the workspace before a window exists.
@MainActor
@Observable
final class FolioServicesHolder {
  private(set) var services: FolioServices?
  @ObservationIgnored private let sync: SyncRuntimes

  init(sync: SyncRuntimes) {
    self.sync = sync
  }

  func open(_ workspace: FolioWorkspace) {
    if let services, services.workspace.store === workspace.store { return }
    let opened = FolioServices(workspace: workspace, sync: sync, defaults: AppDefaults.suite(for: .folio))
    services = opened
    opened.start()
  }

  func close() async {
    let closing = services
    services = nil
    await closing?.stop()
  }
}
