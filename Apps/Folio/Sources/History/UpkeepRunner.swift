import FolioCore
import Foundation
import Observation

/// How the last upkeep went, for the settings screen.
nonisolated struct UpkeepStatus: Equatable {
  var isRunning = false
  /// When a run last ended, since the app was opened.
  var lastRun: Date?
  /// The steps that failed in their last run, each with its error code. They are tried again the next time.
  var failures: [UpkeepStep.Name: String] = [:]
}

/// Keeps the open workspace in order: what recurring templates owe, what has been in the trash too long, old versions, files nothing names, and the texts each
/// sync lost. The core decides which steps are due, so asking often costs little.
@MainActor
@Observable
final class UpkeepRunner {
  private static let interval = Duration.seconds(3600)
  private static let retryDelay = Duration.seconds(60)

  private(set) var status = UpkeepStatus()
  @ObservationIgnored private let workspace: FolioWorkspace
  @ObservationIgnored private var upkeep: (language: TemplateLanguage, steps: WorkspaceUpkeep)?
  @ObservationIgnored private var running: Task<Void, Never>?
  @ObservationIgnored private var hourly: Task<Void, Never>?
  @ObservationIgnored private var keeper: Task<Void, Never>?
  /// Another run was asked for while one was going.
  @ObservationIgnored private var isOwed = false

  init(workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  func start() {
    guard hourly == nil else { return }
    keeper = Task { [workspace] in await Self.keepConflicts(of: workspace) }
    hourly = Task { [weak self] in
      while !Task.isCancelled {
        self?.runIfDue()
        guard (try? await Task.sleep(for: Self.interval)) != nil else { return }
      }
    }
  }

  func stop() {
    for task in [hourly, keeper, running] { task?.cancel() }
    hourly = nil
    keeper = nil
    running = nil
    isOwed = false
    status.isRunning = false
  }

  /// Does nothing before `start` and after `stop`. A run asked for while one is going follows it, so that a day that began meanwhile is not left out.
  func runIfDue() {
    guard hourly != nil else { return }
    guard running == nil else {
      isOwed = true
      return
    }
    let steps = steps()
    status.isRunning = true
    running = Task { [weak self] in
      let report = await steps.run()
      guard !Task.isCancelled else { return }
      self?.finish(report)
    }
  }

  private func finish(_ report: UpkeepReport?) {
    running = nil
    status = Self.status(status, after: report, at: Date())
    guard isOwed else { return }
    isOwed = false
    runIfDue()
  }

  /// A step that was not due keeps what its last run said.
  nonisolated static func status(_ status: UpkeepStatus, after report: UpkeepReport?, at now: Date) -> UpkeepStatus {
    var status = status
    status.isRunning = false
    guard let report else { return status }
    status.lastRun = now
    for entry in report.entries {
      switch entry.outcome {
      case .done: status.failures[entry.step] = nil
      case .failed(let code): status.failures[entry.step] = code
      }
    }
    return status
  }

  /// The words and dates of this device's language, for what is made from a template.
  static var language: TemplateLanguage {
    TemplateLanguage(.current, yes: String(localized: "Yes", table: "History"), no: String(localized: "No", table: "History"))
  }

  /// Made again when the owner's language or region changed, since recurring pages are filled in with its words.
  private func steps() -> WorkspaceUpkeep {
    let language = Self.language
    if let upkeep, upkeep.language == language { return upkeep.steps }
    let steps = WorkspaceUpkeep(workspace, language: language)
    upkeep = (language, steps)
    return steps
  }

  /// Follows the store for as long as the workspace is open. One that fails is tried again after a while, since a text lost to a sync must be told.
  private static func keepConflicts(of workspace: FolioWorkspace) async {
    while !Task.isCancelled {
      try? await ConflictKeeper(workspace).follow()
      guard (try? await Task.sleep(for: retryDelay)) != nil else { return }
    }
  }
}
