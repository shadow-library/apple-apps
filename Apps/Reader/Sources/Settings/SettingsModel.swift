import Foundation
import Observation
import ReaderCore
import ShadowAppShell

struct SettingsContext {
  let settings: any ReaderSettingsStore
  let catalog: CatalogService
  let library: ReaderLibrary
  let notifier: any UpdateNotifier
  let storage: StorageContext?
}

enum SettingsRoute: Hashable {
  case sources
  case source(UUID)
  case updates
  case storage
  case readingDefaults
  case sync
  case about
}

@Observable
final class SettingsModel {
  static let downloadLimits = [1, 5, 10, 25, 50].map { $0 * 1_000_000 }

  let settings = ReadObserver<ReaderSettingsRecord?>()
  let works = ReadObserver<LibraryList>()
  let sources: SourcesModel
  var failure: PresentedError?
  private(set) var notificationPermission: NotificationPermission?
  @ObservationIgnored let context: SettingsContext

  init(context: SettingsContext) {
    self.context = context
    sources = SourcesModel(service: context.catalog)
  }

  var record: ReaderSettingsRecord? { settings.state.value ?? nil }

  var policy: UpdatePolicy { UpdatePolicy(settings: record) }

  var notifies: Bool { policy.notifiesNewChapters && notificationPermission == .granted }

  var notificationsDenied: Bool { policy.notifiesNewChapters && notificationPermission == .denied }

  var appTheme: AppTheme {
    guard case .known(let theme) = record?.appTheme else { return .system }
    return theme
  }

  var followable: [LibraryItem] {
    (works.state.value?.items ?? []).filter { $0.work.followed || $0.work.source != nil }
  }

  var downloadLimits: [Int] {
    Array(Set(Self.downloadLimits + [policy.automaticDownloadLimitBytes])).sorted()
  }

  func observe() async {
    let (store, reads) = (context.settings, context.library.reads)
    async let settings: Void = settings.run { store.observe() }
    async let works: Void = works.run { reads.observeList(LibraryQuery()) }
    async let sources: Void = sources.observe()
    _ = await (settings, works, sources)
  }

  func setAppTheme(_ theme: AppTheme) async {
    await write { $0.appTheme = .known(theme) }
  }

  func setChecksInBackground(_ on: Bool) async {
    await write { $0.checksInBackground = on }
  }

  func setChecksOnWiFiOnly(_ on: Bool) async {
    await write { $0.checksOnWiFiOnly = on }
  }

  func readNotificationPermission() async {
    notificationPermission = await context.notifier.permission()
  }

  /// The preference is kept even when notifications are refused, so turning them on in the system's settings is enough later.
  func setNotifies(_ on: Bool) async {
    if on { notificationPermission = await context.notifier.requestPermission() }
    await write { $0.notifiesNewChapters = on }
  }

  func setDownloadsAutomatically(_ on: Bool) async {
    await write { $0.downloadsAutomatically = on }
  }

  func setDownloadLimit(_ bytes: Int) async {
    await write { $0.automaticDownloadLimitBytes = max(0, bytes) }
  }

  func setFollowed(_ novel: NovelID, _ on: Bool) async {
    do {
      try await context.library.writes.follow(novel, on)
    } catch {
      failure = LibraryErrors.presented(error)
      return
    }
    if !on { await UpdateUnfollow.forget(novel, in: context.catalog.updates) }
  }

  private func write(_ change: @escaping @Sendable (inout ReaderSettingsRecord) -> Void) async {
    do {
      try await context.settings.update(change)
    } catch {
      failure = LibraryErrors.presented(error)
    }
  }
}
