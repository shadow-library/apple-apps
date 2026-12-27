import FolioCore
import Foundation
import Observation
import ShadowAppShell
import ShadowDesignSystem
import ShadowSync
import SwiftUI

/// One page's versions, the one that is looked at and what is done with it.
@MainActor
@Observable
final class HistoryModel {
  nonisolated struct Listing: Sendable, Equatable {
    /// Nil once the page is gone for good.
    var page: PageRecord?
    var versions: [VersionSummary]
  }

  enum Comparison: Hashable, CaseIterable {
    case now, before

    var title: LocalizedStringResource {
      switch self {
      case .now: LocalizedStringResource("The Page Now", table: "History")
      case .before: LocalizedStringResource("The Version Before", table: "History")
      }
    }
  }

  /// What the preview is read for; it is read again when any of it changes.
  struct PreviewRequest: Equatable {
    var version: VersionID?
    var attempts: Int
  }

  struct ChangesRequest: Equatable {
    var version: VersionID?
    /// The version it is compared with; nil for the page as it is now.
    var other: VersionID?
    var isNow: Bool
    var isShown: Bool
    var attempts: Int
    /// How often the page has changed since the sheet opened; 0 for a comparison of two versions.
    var edits: Int

    /// Whether only the page has changed since, so that what is shown may stay until the new answer is there.
    func isSameQuestion(as other: ChangesRequest) -> Bool {
      var own = self
      own.edits = other.edits
      return own == other
    }
  }

  let page: PageID
  let listing = ReadObserver<Listing>()
  var attempts = 0
  var previewAttempts = 0
  var selection: VersionID?
  /// Whether a version is shown beside the list, so that one is always selected.
  var isWide = false
  var showsChanges = true
  var comparison = Comparison.now
  private(set) var detail = Loadable<VersionDetail>.loading
  private(set) var values: [CellChangeText] = []
  private(set) var changes = Loadable<ChangeList>.loading
  /// What `changes` were made for.
  private var answered: ChangesRequest?
  private var edits = 0
  /// Versions that are gone, which the list may still have for a moment.
  private var removed: Set<VersionID> = []
  /// A version that was just made, which the list does not have yet.
  @ObservationIgnored private var expected: VersionID?
  @ObservationIgnored private var isWriting = false
  @ObservationIgnored private let workspace: FolioWorkspace
  @ObservationIgnored private let editors: PageEditors
  @ObservationIgnored private let writes: VersionWrites

  init(page: PageID, workspace: FolioWorkspace, editors: PageEditors, fetch: @escaping AttachmentStore.Fetch) {
    self.page = page
    self.workspace = workspace
    self.editors = editors
    writes = VersionWrites(workspace, fetch: fetch)
  }

  convenience init(page: PageID, services: FolioServices) {
    let sync = services.sync
    self.init(page: page, workspace: services.workspace, editors: services.editors) { blob in try await AttachmentStore.fetch(blob, through: sync) }
  }

  var versions: [VersionSummary] { (listing.state.value?.versions ?? []).filter { !removed.contains($0.id) } }
  var record: PageRecord? { listing.state.value?.page }
  var selected: VersionSummary? { selection.flatMap { id in versions.first { $0.id == id } } }

  /// The one kept before a version; nil for the oldest.
  func previous(of version: VersionID) -> VersionID? {
    guard let index = versions.firstIndex(where: { $0.id == version }), index + 1 < versions.count else { return nil }
    return versions[index + 1].id
  }

  var previewRequest: PreviewRequest { PreviewRequest(version: selection, attempts: previewAttempts) }

  var changesRequest: ChangesRequest {
    ChangesRequest(
      version: selection, other: comparison == .before ? selection.flatMap(previous(of:)) : nil, isNow: comparison == .now, isShown: showsChanges, attempts: previewAttempts,
      edits: comparison == .now ? edits : 0)
  }

  /// Whether `changes` are what is asked for now, the page's last edits aside.
  var hasAnswer: Bool { answered?.isSameQuestion(as: changesRequest) ?? false }

  func observe() async {
    let page = page
    await listing.run {
      workspace.observe(VersionList.kinds.union([.page])) { reads in Listing(page: try reads.page(page), versions: try VersionList.load(page, in: reads).versions) }
    }
  }

  /// The page can be changed in another window or by a sync while its versions are looked at. Not every word is worth reading a long page for.
  func followPage() async {
    let page = page
    let contents = workspace.observe([.page, .block, .cell, .pageTag, .property, .option, .view]) { reads in try PageSnapshot.load(page, in: reads) }
    do {
      for try await _ in contents.dropFirst() {
        edits += 1
        try await Task.sleep(for: .seconds(1))
      }
    } catch {
      // The comparison says itself what cannot be read.
    }
  }

  /// Keeps a version selected beside the preview, and leaves one that has gone.
  func settleSelection() {
    guard listing.state.value != nil, !isWriting else { return }
    if let selection {
      guard !versions.contains(where: { $0.id == selection }) else {
        expected = nil
        return
      }
      guard selection != expected else { return }
    } else if !isWide {
      return
    }
    selection = isWide ? versions.first?.id : nil
  }

  func loadDetail(_ request: PreviewRequest) async {
    guard let version = request.version else { return }
    if detail.value?.summary.id != version { detail = .loading }
    do {
      let loaded = try await writes.detail(version)
      let cells = (loaded.snapshot.cells ?? [:]).map { CellChange(property: $0.key, before: nil, after: $0.value) }
      let values = try await words(for: cells)
      guard !Task.isCancelled else { return }
      self.values = values.filter { !$0.after.isEmpty && $0.name != nil }
      detail = .loaded(loaded)
    } catch {
      guard !Task.isCancelled else { return }
      detail = .failed(FolioErrors.presented(error, headline: HistoryErrors.headline))
    }
  }

  func loadChanges(_ request: ChangesRequest) async {
    guard request.isShown, let version = request.version, request.isNow || request.other != nil else { return }
    if changes.value == nil || answered?.isSameQuestion(as: request) != true { changes = .loading }
    answered = request
    do {
      if request.isNow { await editors.flush(page) }
      let diff = try await Self.diff(request.other ?? version, until: request.isNow ? nil : version, writes)
      let list = await Self.list(diff, values: try await words(for: diff.cells))
      guard !Task.isCancelled else { return }
      changes = .loaded(list)
    } catch {
      guard !Task.isCancelled else { return }
      changes = .failed(FolioErrors.presented(error, headline: HistoryErrors.headline))
    }
  }

  private func words(for cells: [CellChange]) async throws -> [CellChangeText] {
    guard !cells.isEmpty else { return [] }
    let (yes, no) = (String(localized: "Yes", table: "History"), String(localized: "No", table: "History"))
    let untitled = HistoryWords.title("")
    return try await workspace.read { reads in try CellChangeText.load(cells, locale: .current, yes: yes, no: no, untitled: untitled, in: reads) }
  }

  @concurrent
  private nonisolated static func diff(_ version: VersionID, until later: VersionID?, _ writes: VersionWrites) async throws(FolioError) -> SnapshotDiff {
    try await writes.changes(since: version, until: later)
  }

  @concurrent
  private nonisolated static func list(_ diff: SnapshotDiff, values: [CellChangeText]) async -> ChangeList { ChangeList(diff, values: values) }

  /// What is typed but not saved yet has to be in the page before it is kept or replaced.
  func save(named name: String) async throws {
    await editors.flush(page)
    let version = try await writes.save(page, named: name)
    guard isWide else { return }
    (selection, expected) = (version, version)
  }

  /// A named version is a new one in the place of the one it was.
  func name(_ version: VersionID, _ name: String) async throws {
    let wasSelected = selection == version
    isWriting = true
    defer { endWriting() }
    let named = try await writes.name(version, name)
    if named != version { removed.insert(version) }
    if wasSelected { (selection, expected) = (named, named) }
  }

  func delete(_ version: VersionID) async throws {
    let index = versions.firstIndex { $0.id == version } ?? 0
    let others = versions.map(\.id).filter { $0 != version }
    let wasSelected = selection == version
    isWriting = true
    defer { endWriting() }
    try await writes.delete([version])
    removed.insert(version)
    if wasSelected { selection = isWide && !others.isEmpty ? others[min(index, others.count - 1)] : nil }
  }

  private func endWriting() {
    isWriting = false
    settleSelection()
  }

  func restore(_ version: VersionID) async throws -> VersionRestoration {
    await editors.flush(page)
    return try await writes.restore(version)
  }

  func copy(_ version: VersionSummary) async throws -> VersionCopy {
    let day = DateText.day(CivilDate(version.date, in: .current))
    return try await writes.restoreAsCopy(version.id, title: String(localized: "\(HistoryWords.title(version.title)) from \(day)", table: "History"))
  }
}

/// What the sheet does, one thing at a time. A failure is said in the sheet, since the window under it can show nothing meanwhile. Files may have to be fetched for it,
/// so the owner can close the sheet before it is done; what is left to say is for the window then.
@MainActor
@Observable
final class HistoryWork {
  private(set) var isBusy = false
  var failure: PresentedError?
  @ObservationIgnored private var successor: FolioWindowModel?
  /// A screen that changes what it shows can appear anew before it has disappeared.
  @ObservationIgnored private var appearances = 0

  /// Whether the owner has left the screen this was asked for on, and must not be led anywhere by it.
  var hasGone: Bool { successor != nil }

  func leave(to window: FolioWindowModel) {
    appearances = max(0, appearances - 1)
    guard appearances == 0 else { return }
    successor = window
    guard let failure else { return }
    window.failure = failure
    self.failure = nil
  }

  func appear() {
    appearances += 1
    successor = nil
  }

  func run(_ work: @escaping @MainActor () async throws -> Void) {
    guard !isBusy else { return }
    isBusy = true
    Task {
      defer { isBusy = false }
      do {
        try await work()
      } catch is CancellationError {
        return
      } catch {
        let failure = FolioErrors.presented(error, headline: HistoryErrors.headline)
        if let successor { successor.failure = failure } else { self.failure = failure }
      }
    }
  }
}

extension View {
  func historyFailure(_ work: HistoryWork) -> some View { modifier(HistoryFailure(work: work)) }
}

private struct HistoryFailure: ViewModifier {
  let work: HistoryWork
  @Environment(FolioWindowModel.self) private var window

  func body(content: Content) -> some View {
    content.shadowAlert(
      Text(verbatim: work.failure?.headline ?? ""), isPresented: Binding(get: { work.failure != nil }, set: { if !$0 { work.failure = nil } }), presenting: work.failure
    ) { _ in
      Button(role: .cancel) {
      } label: {
        Text("OK", tableName: "History")
      }
      .accessibilityIdentifier(HistoryAccessibilityID.failureOK)
    } message: { failure in
      if let detail = failure.detail { Text(verbatim: detail) }
    }
    .onAppear { work.appear() }
    .onDisappear { work.leave(to: window) }
  }
}
