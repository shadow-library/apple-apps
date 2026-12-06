import Foundation
import ReaderCore
import ShadowAppShell
import Testing

@testable import Reader

@MainActor
@Suite("StorageModel", TestTimeLimit.standard)
struct StorageModelTests {
  @Test("should order entries largest first and total them")
  func shouldOrderAndTotal() throws {
    let small = StorageEntry(novel: try LibraryHarness.novel("a"), title: "A", chapterCount: 1, isFinished: true, bytes: 10)
    let large = StorageEntry(novel: try LibraryHarness.novel("b"), title: "B", chapterCount: 3, isFinished: false, bytes: 300)

    let summary = StorageSummary(entries: [small, large])

    #expect(summary.entries == [large, small])
    #expect(summary.novelBytes == 310)
    #expect(summary.finished == [small])
    #expect(summary.finishedBytes == 10)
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
    try await LibraryHarness.eventually { model.summary.value?.entries.count == 1 }
    let entry = try #require(model.summary.value?.entries.first)
    #expect(entry.bytes > 0)
    #expect(model.searchIndexBytes == 4096)

    await model.removeDownload(entry)

    #expect(model.failure == nil)
    #expect(model.summary.value?.entries.isEmpty == true)
    #expect(await index.removed == [package.novel])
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
    try await LibraryHarness.eventually { model.summary.value?.entries.count == 2 }

    let plan = try #require(model.offloadPlan())
    await model.offload(plan)

    #expect(plan.entries.map(\.novel) == [finished.novel])
    #expect(model.summary.value?.entries.map(\.novel) == [reading.novel])
  }
}
