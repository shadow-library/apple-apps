import FolioCore
import Foundation
import ShadowAppShell
import Testing

@testable import Folio

@Suite("History model", TestTimeLimit.quick)
@MainActor
struct HistoryModelTests {
  /// Runs what the sheet's tasks do until the work is done.
  private func withModel(_ bench: HistoryBench, isWide: Bool = true, _ work: (HistoryModel) async throws -> Void) async throws {
    let model = HistoryModel(page: bench.page, workspace: bench.workspace, editors: bench.editors, fetch: HistoryBench.fetch)
    model.isWide = isWide
    let task = Task { await model.observe() }
    defer { task.cancel() }
    try await bench.until { model.listing.state.value != nil }
    model.settleSelection()
    try await work(model)
  }

  @Test func shouldSelectTheVersionThatWasJustSaved() async throws {
    let bench = try await HistoryBench()
    try await withModel(bench) { model in
      #expect(model.selection == nil && model.versions.isEmpty)
      try await model.save(named: "First")
      try await bench.until { model.versions.count == 1 }
      model.settleSelection()
      #expect(model.selected?.name == "First")
    }
  }

  @Test func shouldFollowAVersionThroughItsNewName() async throws {
    let bench = try await HistoryBench()
    let version = try #require(try await VersionWrites(bench.workspace).snapshotIfNeeded(bench.page))
    try await withModel(bench) { model in
      #expect(model.selection == version)
      try await model.name(version, "First")
      try await bench.until { model.versions.first?.name == "First" }
      model.settleSelection()
      #expect(model.selected?.name == "First" && model.selection != version)
    }
  }

  @Test func shouldGoToTheNextVersionWhenOneIsDeleted() async throws {
    let bench = try await HistoryBench()
    let writes = VersionWrites(bench.workspace)
    let old = try await writes.save(bench.page, named: "Old")
    let new = try await writes.save(bench.page, named: "New")
    try await withModel(bench) { model in
      #expect(model.selection == new && model.previous(of: new) == old && model.previous(of: old) == nil)
      try await model.delete(new)
      #expect(model.selection == old)
      try await model.delete(old)
      #expect(model.selection == nil)
    }
  }

  @Test func shouldOpenNothingByItselfOnANarrowSheet() async throws {
    let bench = try await HistoryBench()
    _ = try await VersionWrites(bench.workspace).save(bench.page, named: "Old")
    try await withModel(bench, isWide: false) { model in #expect(model.selection == nil) }
  }

  @Test func shouldSayWhatChangedSinceAVersionAndRestoreIt() async throws {
    let bench = try await HistoryBench()
    let version = try await VersionWrites(bench.workspace).save(bench.page, named: "Old")
    try await bench.write("One more")
    try await withModel(bench) { model in
      await model.loadChanges(model.changesRequest)
      let changes = try #require(model.changes.value)
      #expect(changes.changed == 1 && changes.added == 0 && !changes.isEmpty)
      await model.loadDetail(model.previewRequest)
      #expect(model.detail.value?.summary.id == version)
      let restoration = try await model.restore(version)
      let restored = try await bench.text()
      #expect(restored == "One")
      _ = try await model.restore(try #require(restoration.saved))
      let back = try await bench.text()
      #expect(back == "One more")
    }
  }

  @Test func shouldCompareWithThePageAsItIsNowWhileItIsEditedElsewhere() async throws {
    let bench = try await HistoryBench()
    _ = try await VersionWrites(bench.workspace).save(bench.page, named: "Old")
    try await withModel(bench) { model in
      await model.loadChanges(model.changesRequest)
      #expect(model.changes.value?.isEmpty == true)
      let before = model.changesRequest
      let following = Task { await model.followPage() }
      defer { following.cancel() }
      try await bench.write("One more")
      try await bench.until { model.changesRequest != before }
      #expect(model.hasAnswer)
      let loading = Task { await model.loadChanges(model.changesRequest) }
      await Task.yield()
      #expect(model.changes.value != nil, "what is shown stays until the newer answer is there")
      await loading.value
      #expect(model.changes.value?.changed == 1)
    }
  }

  @Test func shouldGroupVersionsByTheDayTheyWereKeptOn() async throws {
    let bench = try await HistoryBench()
    for name in ["A", "B"] { _ = try await VersionWrites(bench.workspace).save(bench.page, named: name) }
    let page = bench.page
    let versions = try await bench.workspace.read { reads in try VersionList.load(page, in: reads).versions }
    let days = VersionDay.days(of: versions, in: .current)
    #expect(days.flatMap(\.versions) == versions)
    #expect(Set(days.map(\.id)).count == days.count)
    #expect(VersionDay.days(of: [], in: .current).isEmpty)
  }

  @Test func shouldSayInTheWindowWhatFailsAfterTheSheetHasGone() async throws {
    let bench = try await HistoryBench()
    let (work, window) = (HistoryWork(), FolioWindowModel())
    let (gate, opener) = AsyncStream.makeStream(of: Void.self)
    work.run {
      for await _ in gate { break }
      throw FolioError(.absent, "It is gone.")
    }
    work.leave(to: window)
    #expect(work.hasGone && work.isBusy)
    opener.yield()
    try await bench.until { !work.isBusy }
    #expect(work.failure == nil && window.failure != nil)

    window.failure = nil
    work.appear()
    work.appear()
    work.leave(to: window)
    #expect(!work.hasGone, "it only showed something else")
    work.run { throw FolioError(.absent, "It is gone.") }
    try await bench.until { !work.isBusy }
    #expect(work.failure != nil && window.failure == nil)
    work.leave(to: window)
    #expect(work.failure == nil && window.failure != nil)
  }
}
