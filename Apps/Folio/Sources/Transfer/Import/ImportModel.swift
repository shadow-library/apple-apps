import FolioCore
import Foundation
import Observation
import ShadowAppShell

/// One import, from choosing files to taking it back. Everything that takes time runs in one task, which ends with the sheet.
@MainActor
@Observable
final class ImportModel {
  enum Phase: Equatable {
    case choosing, reading, review, importing, done
    case failed
    case restoring(URL)
  }

  private(set) var phase = Phase.choosing
  private(set) var step: ImportStep?
  private(set) var isStopping = false
  private(set) var draft: ImportDraft?
  private(set) var result: ImportResult?
  /// Why the files could not be read, or why nothing was imported.
  private(set) var failure: PresentedError?
  /// Said in the review after an import that did not come to its end.
  private(set) var isNothingAdded = false
  /// The same, when not all of it could be taken back.
  private(set) var leftSome = false
  /// What was left out or changed by the import that is done.
  private(set) var leftOut: [ImportFinding] = []
  /// The same files are being read in another way, with the review still on screen.
  private(set) var isRereading = false

  var container = PageContainer.workspace
  var isInFolder = false
  var folderTitle = ""
  private(set) var choices = ImportChoices()
  private(set) var openLines: Set<Int> = []
  private(set) var lines: [ImportOutline.Line] = []

  private var files: ImportFiles?
  /// The answers the draft on screen was read with.
  @ObservationIgnored private var readChoices = ImportChoices()
  /// The sheet has gone, and what another app hands over after that is not read any more.
  @ObservationIgnored private var isClosed = false
  @ObservationIgnored private var work: Task<Void, Never>?
  /// Which work the progress is of, since one that was cancelled may still have some to tell.
  @ObservationIgnored private var turn = 0
  @ObservationIgnored private let hold: WakeHold

  init(hold: WakeHold = .system) {
    self.hold = hold
  }

  /// What the chosen files are called: the one, or how many there are.
  var name: String? {
    guard let files, let first = files.urls.first else { return nil }
    return files.urls.count == 1 ? first.lastPathComponent : String(localized: "\(files.urls.count) files", table: "Import")
  }

  /// Whether closing the sheet by accident would undo something.
  var isBusy: Bool { phase == .reading || phase == .importing || isRereading }
  var canImport: Bool { phase == .review && !isRereading && draft?.isEmpty == false }

  /// What the folder is called when its field is left empty.
  var folderName: String {
    draft?.suggestedTitle ?? String(localized: "Imported Pages", table: "Import")
  }

  // Reading.

  func read(_ urls: [URL], in workspace: FolioWorkspace) {
    guard !urls.isEmpty, phase != .importing else { return }
    let files = ImportFiles(urls)
    if !isClosed { read(files, in: workspace) }
  }

  var canReadAgain: Bool { files != nil }

  func readAgain(in workspace: FolioWorkspace) {
    if let files { read(files, in: workspace) }
  }

  private func read(_ files: ImportFiles, in workspace: FolioWorkspace) {
    self.files = files
    letGo()
    choices = ImportChoices()
    forgetTrouble()
    isRereading = false
    phase = .reading
    begin { [choices] model in
      let reader = ImportReader(workspace: workspace)
      do {
        let found = try await model.measured { report in
          switch try await reader.sort(files, report) {
          case .backup(let url): return Found.backup(url)
          case .sources(let sources): return Found.draft(try await reader.draft(sources, choices, report))
          }
        }
        try Task.checkCancellation()
        switch found {
        case .backup(let url): model.phase = .restoring(url)
        case .draft(let draft): model.review(draft)
        }
      } catch {
        guard !Task.isCancelled else { return }
        model.failure = FolioErrors.presented(error, headline: ImportErrors.headline)
        model.phase = .failed
      }
    }
  }

  /// Reads the same files again with another answer to what they leave open.
  func choose(_ choices: ImportChoices, in workspace: FolioWorkspace) {
    guard phase == .review, choices != self.choices, let sources = draft?.sources else { return }
    self.choices = choices
    forgetTrouble()
    isRereading = true
    begin { model in
      do {
        let draft = try await model.measured { report in try await ImportReader(workspace: workspace).draft(sources, choices, report) }
        try Task.checkCancellation()
        model.isRereading = false
        model.show(draft)
      } catch {
        guard !Task.isCancelled else { return }
        model.isRereading = false
        model.choices = model.readChoices
        model.failure = FolioErrors.presented(error, headline: ImportErrors.headline)
      }
    }
  }

  /// The system's picker could not hand anything over.
  func refuse(_ error: any Error) {
    files = nil
    failure = FolioErrors.presented(error, headline: ImportErrors.headline)
    phase = .failed
  }

  /// Leaves the files that were chosen for others.
  func chooseAgain() {
    guard phase != .importing else { return }
    work?.cancel()
    letGo()
    files = nil
    forgetTrouble()
    (isRereading, step) = (false, nil)
    phase = .choosing
  }

  private enum Found {
    case backup(URL)
    case draft(ImportDraft)
  }

  private func review(_ draft: ImportDraft) {
    show(draft)
    openLines = draft.outline.openAtFirst
    lines = draft.outline.visible(open: openLines)
    folderTitle = ""
    isInFolder = draft.suggestedTitle != nil && draft.outline.roots.count > 1
    phase = .review
  }

  private func show(_ draft: ImportDraft) {
    let isSame = self.draft?.outline == draft.outline
    letGo()
    self.draft = draft
    readChoices = choices
    guard !isSame else { return }
    openLines.formIntersection(draft.outline.parents)
    lines = draft.outline.visible(open: openLines)
  }

  func setOpen(_ isOpen: Bool, _ line: ImportOutline.Line) {
    guard let draft else { return }
    if isOpen { openLines.insert(line.id) } else { openLines.remove(line.id) }
    lines = draft.outline.visible(open: openLines)
  }

  // Writing.

  func start(in services: FolioServices) {
    guard canImport, let draft else { return }
    let title = folderTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    let folder = isInFolder ? (title.isEmpty ? folderName : title) : nil
    let (sync, editors, parent) = (services.sync, services.editors, container.parent)
    let run = ImportRun(workspace: services.workspace, draft: draft, container: container, folder: folder) { blob in try? await AttachmentStore.fetch(blob, through: sync) }
    forgetTrouble()
    isStopping = false
    phase = .importing
    begin { model in
      if let parent { await editors.flush(parent) }
      do {
        let result = try await model.measured { report in try await run.start(report) }
        model.result = result
        model.leftOut = draft.findings
        model.letGo()
        model.files = nil
        model.phase = .done
      } catch {
        let stopped = error as? ImportStopped
        let cause = stopped?.cause ?? error
        model.isStopping = false
        model.leftSome = stopped?.leftSome == true
        model.isNothingAdded = !model.leftSome
        if !ImportErrors.isCancellation(cause) { model.failure = FolioErrors.presented(cause, headline: ImportErrors.headline) }
        model.phase = .review
      }
    }
  }

  /// What was written is taken back before the review shows again.
  func stop() {
    guard phase == .importing else { return }
    isStopping = true
    work?.cancel()
  }

  /// Ends whatever runs, once the sheet has gone.
  func close() {
    isClosed = true
    work?.cancel()
    letGo()
    files = nil
  }

  private func begin(_ work: @escaping @MainActor (ImportModel) async -> Void) {
    self.work?.cancel()
    turn += 1
    step = nil
    self.work = Task { [hold] in await hold.during { await work(self) } }
  }

  /// Hands on how far the work is, as often as an eye can follow and no more.
  private func measured<Value: Sendable>(_ work: (@escaping ImportStepHandler) async throws -> Value) async throws -> Value {
    let (steps, feed) = AsyncStream.makeStream(of: ImportStep.self, bufferingPolicy: .bufferingNewest(1))
    let turn = turn
    let watch = Task {
      for await step in steps where turn == self.turn {
        self.step = step
        try? await Task.sleep(for: .milliseconds(80))
      }
    }
    defer {
      feed.finish()
      watch.cancel()
    }
    return try await work { feed.yield($0) }
  }

  private func forgetTrouble() {
    failure = nil
    (isNothingAdded, leftSome) = (false, false)
  }

  /// A plan deletes what it unpacked once nobody holds it, which can be thousands of files. The views and the work that hold it still are done with it by then.
  private func letGo() {
    guard let held = draft else { return }
    draft = nil
    Task.detached(priority: .utility) {
      try? await Task.sleep(for: .seconds(1))
      withExtendedLifetime(held) {}
    }
  }
}
