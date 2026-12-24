import FolioCore
import Foundation
import Observation
import ShadowAppShell

/// Asks how pages are to be exported, says what there is to export, and makes the file.
@MainActor
@Observable
final class ExportModel {
  enum Phase: Equatable {
    case opening
    case unusable(PresentedError)
    case ready
    case working
    case failed(PresentedError)
    case done(ExportOutcome)
  }

  /// What the counts belong to; another one asks for new counts.
  struct Question: Hashable {
    let scope: ExportScope?
    let attempt: Int
  }

  let request: ExportRequest
  var choices: ExportChoices
  private(set) var phase = Phase.opening
  private(set) var subject: ExportSubject?
  /// The formats there is something for.
  private(set) var kinds: [ExportKind] = []
  /// Nil while it is being counted.
  private(set) var overview: ExportOverview?
  private(set) var step: TransferStep?
  private(set) var isStopping = false

  private let workspace: FolioWorkspace
  private let memory: ExportMemory
  private let source: @MainActor () -> AttachmentSource?
  private var attempt = 0
  @ObservationIgnored private var counted: ExportScope?
  @ObservationIgnored private var work: Task<Void, Never>?

  convenience init(request: ExportRequest, services: FolioServices) {
    self.init(request: request, workspace: services.workspace, defaults: services.defaults) { [weak services] in services?.attachmentSource }
  }

  init(
    request: ExportRequest, workspace: FolioWorkspace, defaults: UserDefaults, locale: Locale = .autoupdatingCurrent,
    source: @escaping @MainActor () -> AttachmentSource? = { nil }
  ) {
    self.request = request
    self.workspace = workspace
    self.source = source
    memory = ExportMemory(defaults: defaults, locale: locale)
    choices = memory.choices(for: request)
  }

  var isWorking: Bool { phase == .working }
  var canExport: Bool { isReady && work == nil }
  /// Whether an attachment that is not here can be asked for.
  var canFetch: Bool { source() != nil }
  var hasContents: Bool {
    get { choices.hasContents ?? overview.map { $0.counts.pages + $0.counts.databases > 1 } ?? false }
    set { choices.hasContents = newValue }
  }
  var question: Question { Question(scope: subject.map { choices.scope(of: $0) }, attempt: attempt) }

  private var isReady: Bool {
    switch phase {
    case .ready, .failed: true
    default: false
    }
  }

  /// Reads what was chosen, then counts what is in it, again whenever a choice changes that.
  func look() async {
    do {
      if subject == nil { try await open() }
      guard let scope = question.scope, scope != counted else { return }
      let found = try await ExportJob.exporter(workspace).overview(of: scope)
      guard !Task.isCancelled else { return }
      overview = found
      counted = scope
    } catch {
      if TransferErrors.isStop(error) { return }
      if subject == nil { phase = .unusable(TransferErrors.presented(error, during: .exporting)) }
      overview = nil
      counted = nil
    }
  }

  func lookAgain() {
    guard case .unusable = phase else { return }
    phase = .opening
    attempt += 1
  }

  func export() {
    guard canExport, let subject else { return }
    memory.keep(choices, of: request)
    phase = .working
    step = nil
    work = Task {
      phase = await make(of: subject)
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

  /// The sheet has gone, and what was not saved goes with it.
  func leave() {
    work?.cancel()
    if case .done(let outcome) = phase { outcome.file.folder?.remain() }
  }

  private func open() async throws {
    await UnsavedWork.shared.flushAll(within: .seconds(10))
    let subject = try await ExportSubject.read(request, in: workspace)
    var whole = choices
    whole.kind = .csv
    let scope = whole.scope(of: subject)
    var found: ExportOverview?
    do {
      found = try await ExportJob.exporter(workspace).overview(of: scope)
    } catch {
      // The settings and templates of a workspace without pages can still be backed up.
      guard error.reason == .exportEmpty, subject.isWorkspace else { throw error }
    }
    try Task.checkCancellation()
    kinds = kinds(for: subject, found)
    if !kinds.contains(choices.kind), let first = kinds.first { choices.kind = first }
    overview = found
    counted = scope
    self.subject = subject
    phase = .ready
  }

  private func kinds(for subject: ExportSubject, _ overview: ExportOverview?) -> [ExportKind] {
    if case .print = request { return [.pdf] }
    guard let counts = overview?.counts else { return [.backup] }
    let files: [ExportKind] = [.pdf, .markdown, .html] + (counts.databases > 0 ? [.csv] : [])
    return subject.isWorkspace ? [.backup] + files : files + [.pages]
  }

  private func make(of subject: ExportSubject) async -> Phase {
    var choices = choices
    choices.hasContents = hasContents
    do {
      await UnsavedWork.shared.flushAll(within: .seconds(10))
      try Task.checkCancellation()
      let job = ExportJob(workspace: workspace, subject: subject, choices: choices, source: source(), folder: try TransferFolder())
      return .done(try await TransferWork.run(showing: { [weak self] in self?.step = $0 }, work: { report in try await job.run(report) }))
    } catch {
      return TransferErrors.isStop(error) ? .ready : .failed(TransferErrors.presented(error, during: .exporting))
    }
  }
}
