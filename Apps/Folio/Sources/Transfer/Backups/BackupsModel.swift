import FolioCore
import Foundation
import Observation
import ShadowAppShell

/// Makes a whole backup for the owner to keep, and lists those this device made by itself.
@MainActor
@Observable
final class BackupsModel {
  struct Finished: Equatable {
    let file: FinishedFile
    let summary: BackupSummary
  }

  enum Making: Equatable {
    case idle, working
    case ready(Finished)
    case failed(PresentedError)
  }

  private(set) var making = Making.idle
  private(set) var step: TransferStep?
  private(set) var isStopping = false
  /// Nil until the list was read for the first time.
  private(set) var entries: [SafetyBackups.Entry]?
  private(set) var listFailure: PresentedError?
  /// Rises to read the list again.
  private(set) var attempt = 0
  /// Said in an alert.
  var failure: PresentedError?

  private let workspace: FolioWorkspace
  private let backups: AutomaticBackups
  private let source: @MainActor () -> AttachmentSource?
  @ObservationIgnored private var work: Task<Void, Never>?

  convenience init(services: FolioServices) {
    self.init(workspace: services.workspace, backups: services.backups) { [weak services] in services?.attachmentSource }
  }

  init(workspace: FolioWorkspace, backups: AutomaticBackups, source: @escaping @MainActor () -> AttachmentSource? = { nil }) {
    self.workspace = workspace
    self.backups = backups
    self.source = source
  }

  func backUp() {
    guard work == nil else { return }
    making = .working
    step = nil
    work = Task {
      await export()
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

  /// The screen has gone, and whatever was not saved goes with it.
  func leave() {
    work?.cancel()
    guard case .ready(let finished) = making else { return }
    finished.file.folder?.remain()
    making = .idle
  }

  func load() async {
    do {
      let entries = try await backups.entries()
      self.entries = entries
      listFailure = nil
    } catch {
      if !TransferErrors.isStop(error) { listFailure = TransferErrors.presented(error, during: .restoring) }
    }
  }

  func loadAgain() { attempt += 1 }

  func delete(_ entry: SafetyBackups.Entry) {
    do {
      try backups.delete(entry)
      entries?.removeAll { $0.id == entry.id }
    } catch {
      failure = TransferErrors.presented(error, during: .backingUp)
    }
  }

  private func export() async {
    do {
      await UnsavedWork.shared.flushAll(within: .seconds(10))
      try Task.checkCancellation()
      let folder = try TransferFolder()
      let name = PageWords.workspace(try await workspace.read { reads in try reads.settings() })
      let url = folder.file(BackupExporter.fileName(for: name, on: workspace.moment().today))
      let exporter = BackupExporter(workspace, appVersion: FolioServices.appVersion)
      let source = source()
      let result = try await TransferWork.run(
        showing: { [weak self] in self?.show($0) }, work: { report in try await exporter.export(to: url, source: source, progress: report) })
      #if DEBUG
        if FolioUITestMode.current != nil { try FolioUITestBackupFile.save(result.url) }
      #endif
      making = .ready(Finished(file: FinishedFile(url: result.url, bytes: result.bytes, in: folder), summary: result.summary))
    } catch {
      making = TransferErrors.isStop(error) ? .idle : .failed(TransferErrors.presented(error, during: .backingUp))
    }
  }

  private func show(_ progress: BackupProgress) {
    let title =
      switch progress.stage {
      case .checking, .records: LocalizedStringResource("Writing pages", table: "Transfer")
      case .files: LocalizedStringResource("Adding attachments", table: "Transfer")
      }
    step = TransferStep(title: title, fraction: progress.fraction < 1 ? progress.fraction : nil)
  }
}
