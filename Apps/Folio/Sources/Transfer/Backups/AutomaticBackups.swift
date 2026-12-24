import FolioCore
import Foundation
import Observation
import ShadowAppShell
import ShadowStore

/// The backups this device makes of the open workspace by itself, once a day and before anything that changes a lot. Whether it makes the daily ones is this device’s
/// choice; those before a restore or an import are always made.
@MainActor
@Observable
final class AutomaticBackups {
  nonisolated static let key = "com.shadow.apps.folio.backups.automatic"

  private(set) var isOn: Bool
  /// Rises when the backups in the folder changed.
  private(set) var revision = 0
  /// Why the last daily backup could not be made.
  private(set) var failure: PresentedError?
  /// Nil for a workspace that is not on disk.
  @ObservationIgnored let backups: SafetyBackups?
  @ObservationIgnored private let workspace: FolioWorkspace
  @ObservationIgnored private let directory: URL?
  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private var running: Task<Void, Never>?
  @ObservationIgnored private var isStarted = false

  init(workspace: FolioWorkspace, defaults: UserDefaults) {
    self.workspace = workspace
    self.defaults = defaults
    isOn = defaults.object(forKey: Self.key) as? Bool ?? true
    directory = workspace.store.blobDirectory.map(Self.directory)
    backups = directory.map { SafetyBackups(workspace, in: $0, appVersion: FolioServices.appVersion) }
  }

  /// Beside the workspace’s own folder, since whatever deletes the workspace deletes that one whole.
  nonisolated static func directory(besideBlobs blobs: URL) -> URL {
    let workspace = blobs.deletingLastPathComponent()
    return workspace.deletingLastPathComponent().appending(path: workspace.lastPathComponent + ".backups", directoryHint: .isDirectory)
  }

  func start() {
    isStarted = true
  }

  func stop() {
    isStarted = false
    running?.cancel()
    running = nil
  }

  /// Stops, and returns once nothing is being written any more, since the folder may be about to go.
  func stopWriting() async {
    let last = running
    stop()
    await last?.value
  }

  func setOn(_ isOn: Bool) {
    guard isOn != self.isOn else { return }
    self.isOn = isOn
    defaults.set(isOn, forKey: Self.key)
    if isOn { runIfDue() } else { failure = nil }
  }

  /// Makes today’s backup unless there is one. Asking often costs little.
  func runIfDue() {
    guard isStarted, isOn, running == nil, let backups else { return }
    running = Task { [weak self] in
      do {
        await self?.prepare()
        let made = try await backups.makeDaily()
        self?.ended(changed: made != nil, failure: nil)
      } catch {
        guard !Task.isCancelled else { return }
        self?.ended(changed: false, failure: TransferErrors.presented(error, during: .backingUp))
      }
    }
  }

  /// Does nothing for a workspace that is not on disk or holds nothing, which has nothing to lose. What is still being typed belongs to it.
  func make(_ reason: SafetyBackups.Reason) async throws {
    guard let backups else { return }
    await UnsavedWork.shared.flushAll(within: .seconds(10))
    guard try await !BackupRestorer(workspace).isEmpty() else { return }
    await prepare()
    try await backups.make(reason)
    revision += 1
  }

  func entries() async throws -> [SafetyBackups.Entry] { try await backups?.entries() ?? [] }

  func delete(_ entry: SafetyBackups.Entry) throws {
    try backups?.delete(entry)
    revision += 1
  }

  /// For whoever deletes the workspace itself.
  func deleteAll() async throws {
    running?.cancel()
    await running?.value
    running = nil
    guard let directory else { return }
    try await Self.remove(directory)
    revision += 1
  }

  private func ended(changed: Bool, failure: PresentedError?) {
    running = nil
    self.failure = failure
    if changed { revision += 1 }
  }

  /// The device’s own backup holds the workspace already.
  private func prepare() async {
    guard let directory else { return }
    await Self.exclude(directory)
  }

  @concurrent
  private nonisolated static func exclude(_ directory: URL) async {
    var directory = directory
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? directory.setResourceValues(values)
  }

  @concurrent
  private nonisolated static func remove(_ directory: URL) async throws {
    guard FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) else { return }
    try FileManager.default.removeItem(at: directory)
  }
}
