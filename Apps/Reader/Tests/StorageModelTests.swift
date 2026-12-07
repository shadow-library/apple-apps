import Foundation
import ReaderCore
import ShadowAppShell
import ShadowSync
import Testing

@testable import Reader

nonisolated struct FixedRelease: DownloadRemoving {
  let release: SpaceRelease

  func remove(_ novel: NovelID) async throws {}

  func releaseUnused() async throws -> SpaceRelease { release }
}

@MainActor
@Suite("StorageModel", TestTimeLimit.standard)
struct StorageModelTests {
  @Test("should say space was freed only when a release freed some, and how sync or a running download changes that")
  func shouldStateFreedSpaceTruthfully() {
    #expect(StorageNotice(.released(downloads: .released(count: 2, bytes: 300), covers: .released(count: 0, bytes: 0))) == .freed(bytes: 300))
    #expect(StorageNotice(.released(downloads: .released(count: 0, bytes: 0), covers: .released(count: 0, bytes: 0))) == nil)
    #expect(StorageNotice(.released(downloads: .managedBySync, covers: .released(count: 1, bytes: 10))) == .freedBySync)
    #expect(StorageNotice(.released(downloads: .released(count: 1, bytes: 40), covers: .managedBySync)) == .freed(bytes: 40))
    #expect(StorageNotice(.postponed) == .freedLater)
  }

  @Test("should measure stored novels and forget one whose download is removed")
  func shouldMeasureAndRemove() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let package = try LibraryHarness.package()
    try await harness.add(package)
    let index = RecordingSearchIndex()
    let model = StorageModel(context: harness.context(onDevice: [package.novel], searchIndex: index).storage)
    let observing = Task { await model.observe() }
    defer { observing.cancel() }
    try await LibraryHarness.eventually { model.summary.state.value?.onDevice.count == 1 }
    let entry = try #require(model.summary.state.value?.onDevice.first)
    #expect(entry.bytes > 0)
    #expect(model.summary.state.value?.totalBytes == entry.bytes)
    #expect(model.searchIndexBytes == 4096)

    await model.removeDownload(entry)

    #expect(model.failure == nil)
    try await LibraryHarness.eventually { model.summary.state.value?.onDevice.isEmpty == true }
    #expect(await index.removed == [package.novel])
  }

  @Test("should report what a removal freed")
  func shouldReportFreedSpace() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let package = try LibraryHarness.package()
    try await harness.add(package)
    let freed = SpaceRelease.released(downloads: .released(count: 2, bytes: 22), covers: .released(count: 0, bytes: 0))
    let model = StorageModel(context: harness.context(onDevice: [package.novel], downloads: FixedRelease(release: freed)).storage)
    let observing = Task { await model.observe() }
    defer { observing.cancel() }
    try await LibraryHarness.eventually { model.summary.state.value?.onDevice.count == 1 }

    await model.removeDownload(try #require(model.summary.state.value?.onDevice.first))

    #expect(model.notice == .freed(bytes: 22))
    model.dismissNotice()
    #expect(model.notice == nil)
  }

  @Test("should free the files of a removed download on a library that never synced")
  func shouldFreeFilesWithoutSync() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let package = try LibraryHarness.package()
    try await harness.add(package)
    let remover = DownloadRemover(stores: harness.stores, searchIndex: NoSearchIndex())

    try await remover.remove(package.novel)

    #expect(try await remover.releaseUnused() == .released(downloads: .released(count: 0, bytes: 0), covers: .released(count: 0, bytes: 0)))
    #expect(
      try await ContentRelease.releaseUnused(in: harness.stores, olderThan: .zero).freedBytes == "It rained.".utf8.count + "She climbed.".utf8.count)
  }

  @Test("should offer to offload only finished novels")
  func shouldOffloadFinished() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let finished = try LibraryHarness.package()
    let reading = try LibraryHarness.package(novel: "salt-road", title: "Salt Road")
    try await harness.add(finished)
    try await harness.add(reading)
    let context = harness.context(onDevice: [finished.novel, reading.novel])
    try await context.library.writes.setStatus(.finished, of: finished.novel)
    let model = StorageModel(context: context.storage)
    let observing = Task { await model.observe() }
    defer { observing.cancel() }
    try await LibraryHarness.eventually { model.summary.state.value?.finished.count == 1 }

    let plan = try #require(model.offloadPlan())
    await model.offload(plan)

    #expect(plan.entries.map(\.novel) == [finished.novel])
    try await LibraryHarness.eventually { model.summary.state.value?.onDevice.map(\.novel) == [reading.novel] }
  }

  @Test("should list content left behind by a novel removed from the library so it can be cleaned")
  func shouldListOrphans() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let package = try LibraryHarness.package()
    try await harness.add(package)
    let context = harness.context(onDevice: [package.novel])
    try await context.library.writes.removeFromLibrary(package.novel)
    let model = StorageModel(context: context.storage)
    let observing = Task { await model.observe() }
    defer { observing.cancel() }
    try await LibraryHarness.eventually { model.summary.state.value?.orphans.count == 1 }

    await model.removeDownload(try #require(model.summary.state.value?.orphans.first))

    try await LibraryHarness.eventually { model.summary.state.value?.onDevice.isEmpty == true }
  }
}
