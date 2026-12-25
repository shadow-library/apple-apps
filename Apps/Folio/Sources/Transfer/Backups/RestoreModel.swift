import FolioCore
import Foundation
import Observation
import ShadowAppShell
import ShadowSyncRuntime

/// What sync can say about a workspace that looks empty: whether it is, or whether another device’s pages may still arrive.
nonisolated enum SyncStanding: Equatable, Sendable {
  case settled, looking, stuck

  /// `.off` is also the status before sync has looked at its storage, so it counts only with the phase that says none is attached.
  init(_ status: SyncStatus, phase: SyncPhase?) {
    switch status {
    case .upToDate: self = .settled
    case .off: self = phase == .detached ? .settled : .looking
    case .syncing: self = .looking
    case .attentionNeeded: self = .stuck
    }
  }

  @MainActor
  static func now(of sync: SyncRuntimes) async -> SyncStanding {
    if sync.isInert { return .settled }
    guard sync.hasStarted else { return .looking }
    guard let runtime = sync.runtime else { return .stuck }
    return SyncStanding(sync.status, phase: await runtime.currentPhase)
  }
}

/// Checks a backup, says where it can go and puts it there. The file is copied first, so that nothing can change it or take it away in between.
@MainActor
@Observable
final class RestoreModel {
  enum Placement: CaseIterable {
    case exactly
    case copy
    /// The workspace is empty, but only as far as this device knows.
    case copyWhileSyncLooks, copyWhileSyncIsStuck

    /// `TransferAccessibilityID.restorePlacementKeys`.
    nonisolated var key: String {
      switch self {
      case .exactly: "exactly"
      case .copy: "copy"
      case .copyWhileSyncLooks: "copy-while-sync-looks"
      case .copyWhileSyncIsStuck: "copy-while-sync-is-stuck"
      }
    }
  }

  struct Failure: Equatable {
    let error: PresentedError
    /// What the workspace is like now, when the owner may wonder.
    var note: Note?

    enum Note {
      case nothingChanged, noSafetyBackup
    }
  }

  enum Outcome: Equatable {
    case exactly(RestoredBackup)
    case copied(CopiedContent)

    /// `TransferAccessibilityID.restoreOutcomeKeys`.
    nonisolated var key: String {
      switch self {
      case .exactly: "exactly"
      case .copied: "copied"
      }
    }
  }

  enum Phase: Equatable {
    case checking, ready, restoring
    case unusable(Failure)
    case failed(Failure)
    case done(Outcome)
  }

  private(set) var phase = Phase.checking
  private(set) var summary: BackupSummary?
  private(set) var placement: Placement?
  private(set) var step: TransferStep?
  private(set) var isStopping = false
  /// The workspace was empty when the owner was told so, and no longer when it mattered.
  private(set) var placementChanged = false
  /// Rises to check the file again.
  private(set) var attempt = 0

  private let file: URL
  private let workspace: FolioWorkspace
  private let backups: AutomaticBackups
  /// Asked for when it is needed, since sync may start only after the sheet has come up.
  private let source: @MainActor () -> AttachmentSource?
  private let standing: @MainActor () async -> SyncStanding
  @ObservationIgnored private var folder: TransferFolder?
  @ObservationIgnored private var copy: URL?
  @ObservationIgnored private var work: Task<Void, Never>?

  convenience init(file: URL, services: FolioServices) {
    let sync = services.sync
    self.init(
      file: file, workspace: services.workspace, backups: services.backups, source: { [weak services] in services?.attachmentSource },
      standing: { await SyncStanding.now(of: sync) })
  }

  init(
    file: URL, workspace: FolioWorkspace, backups: AutomaticBackups, source: @escaping @MainActor () -> AttachmentSource? = { nil },
    standing: @escaping @MainActor () async -> SyncStanding = { .settled }
  ) {
    self.file = file
    self.workspace = workspace
    self.backups = backups
    self.source = source
    self.standing = standing
  }

  var fileName: String { file.lastPathComponent }
  var isBusy: Bool { phase == .restoring }

  var folderTitle: String {
    let day = (summary?.created ?? .now).formatted(.dateTime.day().month(.wide).year())
    return String(localized: "Backup from \(day)", table: "Transfer")
  }

  /// Lasts until the file has been read, and ends with the view that asks for it.
  func check() async {
    guard phase == .checking else { return }
    step = nil
    do {
      let folder = try folder ?? TransferFolder()
      let file = file
      let held = copy
      let (local, summary) = try await TransferWork.run(
        showing: { [weak self] in self?.show($0) },
        work: { report in
          let local = if let held { held } else { try await PickedFile.copy(file, into: folder) }
          return (local, try await BackupReader.inspect(local, progress: report))
        })
      self.folder = folder
      copy = local
      self.summary = summary
      placement = try await place()
      phase = .ready
    } catch {
      if !TransferErrors.isStop(error) { phase = .unusable(Failure(error: TransferErrors.presented(error, during: .restoring))) }
    }
    step = nil
  }

  func checkAgain() {
    guard case .unusable = phase else { return }
    phase = .checking
    attempt += 1
  }

  /// Sync may settle, or the workspace fill, while the owner reads.
  func placeAgain() async {
    guard phase == .ready, let found = try? await place(), phase == .ready else { return }
    placement = found
  }

  func restore() {
    guard phase == .ready || isFailed, let copy, let placement, work == nil else { return }
    phase = .restoring
    placementChanged = false
    step = nil
    work = Task {
      DeviceAwake.begin()
      defer { DeviceAwake.end() }
      await restore(copy, placement)
      isStopping = false
      step = nil
      work = nil
    }
  }

  func stop() {
    guard let work, !isStopping else { return }
    isStopping = true
    work.cancel()
  }

  private var isFailed: Bool { if case .failed = phase { true } else { false } }

  private func restore(_ copy: URL, _ placement: Placement) async {
    do {
      let isEmpty = try await BackupRestorer(workspace).isEmpty()
      if placement == .exactly {
        let found = try await place()
        if found != .exactly { return ask(again: found) }
      } else if !isEmpty, try await !keepWhatThereIs() {
        return
      }
      try Task.checkCancellation()
      let restorer = BackupRestorer(workspace)
      let title = folderTitle
      let source = source()
      let outcome = try await TransferWork.run(
        showing: { [weak self] in self?.show($0) },
        work: { report in
          if placement == .exactly { return Outcome.exactly(try await restorer.restoreExactly(from: copy, source: source, progress: report)) }
          return Outcome.copied(try await restorer.restoreAsCopy(from: copy, folder: title, source: source, progress: report))
        })
      phase = .done(outcome)
      folder = nil
    } catch {
      if TransferErrors.isStop(error) {
        phase = .ready
      } else if (error as? FolioError)?.reason == .backupNotEmpty {
        ask(again: .copy)
      } else {
        phase = .failed(Failure(error: TransferErrors.presented(error, during: .restoring), note: .nothingChanged))
      }
    }
  }

  private func ask(again placement: Placement) {
    self.placement = placement
    placementChanged = true
    phase = .ready
  }

  /// False when it could not be done, which ends the restore.
  private func keepWhatThereIs() async throws -> Bool {
    step = TransferStep(title: LocalizedStringResource("Making a backup of your workspace first", table: "Transfer"))
    do {
      try await backups.make(.restore)
      return true
    } catch {
      if TransferErrors.isStop(error) { throw error }
      phase = .failed(Failure(error: TransferErrors.presented(error, during: .backingUp), note: .noSafetyBackup))
      return false
    }
  }

  private func place() async throws -> Placement {
    guard try await BackupRestorer(workspace).isEmpty() else { return .copy }
    return switch await standing() {
    case .settled: .exactly
    case .looking: .copyWhileSyncLooks
    case .stuck: .copyWhileSyncIsStuck
    }
  }

  private func show(_ progress: BackupProgress) {
    let title =
      switch (phase, progress.stage) {
      case (.checking, _): LocalizedStringResource("Checking the backup", table: "Transfer")
      case (_, .checking): LocalizedStringResource("Reading the backup", table: "Transfer")
      case (_, .records): LocalizedStringResource("Bringing back pages", table: "Transfer")
      case (_, .files): LocalizedStringResource("Bringing back attachments", table: "Transfer")
      }
    // What follows the last report of a stage reports nothing itself.
    step = TransferStep(title: title, fraction: progress.fraction < 1 ? progress.fraction : nil)
  }
}
