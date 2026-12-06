import Foundation
import Testing

@testable import ReaderCore

@Suite("UpdatesList", TestTimeLimit.standard)
struct UpdatesListTests {
  private typealias Fixture = ReaderStoreFixture

  private static let first = SiteNovel()
  private static let other = SiteNovel(id: "lantern-keeper-77aa", title: "Lantern Keeper")
  private static let third = FixtureChapter.numbered(3, "# Low Water\n\nThe harbour emptied overnight.")

  @Test func shouldListEveryFollowedNovelWithWhatItsUpdateTakes() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first, Self.other])
      try await harness.followAndDownload(Self.first)
      let engine = harness.engine()
      try await engine.follow(try harness.site.entry(Self.other), from: harness.source)
      let next = Self.first.with {
        $0.revision = "rev-2"
        $0.chapters[0].text = "# The Salt Road\n\nA gull cried."
        $0.chapters.append(Self.third)
      }
      try harness.site.publish([next, Self.other])
      _ = try await engine.check()

      let list = try await engine.list()
      #expect(list.items.map(\.title) == ["Lantern Keeper", "Salt & Static"])
      let waiting = try #require(list.items.last)
      guard case .available(let update) = waiting.state else {
        Issue.record("expected an update, found \(waiting.state)")
        return
      }
      #expect(update.revision == "rev-2")
      #expect(waiting.newChapters == 1)
      #expect(waiting.revisedChapters == 1)
      #expect(waiting.removedChapters == 0)
      #expect(waiting.bytesToDownload == update.bytesToDownload)
      #expect(waiting.lastCheckedAt == UpdateHarness.now)
      #expect(waiting.failure == nil)
      #expect(list.items.first?.state == .notDownloaded)
      #expect(list.available.map(\.novel) == [try Fixture.novel(Self.first.id)])
      #expect(list.sources.map(\.name) == ["Public Repository"])
      #expect(list.sources.first?.followed == 2)
      #expect(list.sources.first?.checkedAt == UpdateHarness.now)

      try await engine.apply(update)
      #expect(try await engine.list().items.last?.state == .upToDate)
      #expect(try await engine.list().items.last?.updatedFromSourceAt == UpdateHarness.now)
    }
  }

  @Test func shouldShowAnUpdateUnderWayAndTheSourceThatCouldNotBeReached() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      try await harness.followAndDownload(Self.first)
      try harness.site.publish([Self.first.with { $0.revision = "rev-2" }.with { $0.chapters.append(Self.third) }])
      let gate = StageGate()
      let (reached, signal) = AsyncStream<Void>.makeStream()
      let engine = harness.engine { stage async throws(UpdateError) in
        guard stage == .downloaded else { return }
        signal.yield()
        await gate.wait()
      }
      let update = try #require(try await engine.check().available.first)
      let task = Task { try await engine.apply(update) }
      for await _ in reached { break }
      guard case .updating(.downloading(let received, let total)) = try await engine.list().items.first?.state else {
        Issue.record("expected the update to be listed as under way")
        return
      }
      #expect(received == total)
      await gate.open()
      _ = try await task.value

      harness.site.fail("index.json")
      _ = try await engine.check()
      let source = try #require(try await engine.list().sources.first)
      #expect(source.failureCode == "catalog.unavailable")
      #expect(source.retryAfter == UpdateHarness.now.addingTimeInterval(UpdatePolicy.firstRetry))
      #expect(try await engine.list().items.first?.state == .upToDate)
    }
  }

  @Test func shouldEmitTheListAgainWhenAnUpdateLands() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      try await harness.followAndDownload(Self.first)
      try harness.site.publish([Self.first.with { $0.revision = "rev-2" }.with { $0.chapters.append(Self.third) }])
      let engine = harness.engine()
      _ = try await engine.check()

      var lists = engine.observeList().makeAsyncIterator()
      let before = try #require(try await lists.next())
      let update = try #require(before.available.first)
      try await engine.apply(update)
      var after = try #require(try await lists.next())
      while after.items.first?.state != .upToDate { after = try #require(try await lists.next()) }
      #expect(after.available.isEmpty)
    }
  }

  @Test func shouldRebuildTheListOnlyWhenTheStoresChangeNotOnEveryProgressTick() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      try await harness.followAndDownload(Self.first)
      let engine = harness.engine()
      var lists = engine.observeList().makeAsyncIterator()
      _ = try await lists.next()
      let novel = try Fixture.novel(Self.first.id)
      let (builds, signals) = (await engine.listBuilds, await engine.activitySignals)

      await engine.setActivity(.preparing, of: novel)
      for received in 1...200 { await engine.setActivity(.downloading(received: received, total: 200), of: novel) }
      await engine.setActivity(.applying, of: novel)
      await engine.setActivity(nil, of: novel)
      #expect(await engine.activitySignals - signals == 4)
      #expect(await engine.listBuilds - builds <= 1)
    }
  }

  @Test func shouldStopObservingTheEngineOnceTheListIsNoLongerObserved() async throws {
    try await UpdateHarness.run { harness in
      let engine = harness.engine()
      let observing = Task {
        for try await _ in engine.observeList() {}
      }
      try await Self.eventually { await engine.observerCount == 1 }
      observing.cancel()
      try await Self.eventually { await engine.observerCount == 0 }
    }
  }

  @Test func shouldListANovelWhoseSourceWasRemoved() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      try await harness.followAndDownload(Self.first)
      try await LibraryWrites(stores: harness.stores, clock: { UpdateHarness.now }).removeSource(harness.source)
      let list = try await harness.engine().list()
      #expect(list.items.map(\.state) == [.sourceRemoved])
      #expect(list.sources.isEmpty)
    }
  }

  private static func eventually(_ condition: () async -> Bool) async throws {
    for _ in 0..<1_000 {
      if await condition() { return }
      try await Task.sleep(for: .milliseconds(2))
    }
    Issue.record("the condition never held")
  }
}
