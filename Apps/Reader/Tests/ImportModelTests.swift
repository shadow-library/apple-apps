import Foundation
import ReaderCore
import ShadowAppShell
import Testing

@testable import Reader

@MainActor
@Suite("NovelImportModel", TestTimeLimit.standard)
struct ImportModelTests {
  private let file = URL(fileURLWithPath: "/nonexistent/glass-stair.shadownovel")

  @Test("should review a new novel and add it once confirmed")
  func shouldReviewAndAddNewNovel() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let package = try LibraryHarness.package()
    let sideEffects = RecordingSideEffects()
    let model = NovelImportModel(importer: PackageImporter(importer: ContentImporter(stores: harness.stores)) { package }, sideEffects: sideEffects)

    await model.open(url: file)

    let review = try #require(model.review)
    #expect(!review.isUpdate)
    #expect(review.canApply)
    #expect(review.preview.newCount == 2)
    #expect(review.firstTag == "mystery")
    let novel = await model.confirm()
    #expect(novel == package.novel)
    #expect(model.phase == .idle)
    await model.sideEffectsRun?.value
    #expect(await sideEffects.outcomes == [package.novel])
    #expect(try await harness.content.hasContent(package.novel))
  }

  @Test("should show an update's new and revised chapters")
  func shouldShowUpdateCounts() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    try await harness.add(try LibraryHarness.package())
    let update = try LibraryHarness.package(
      revision: "r2",
      chapters: [
        FixtureChapter(id: "c1", number: 1, title: "Arrival", text: "It rained."), FixtureChapter(id: "c2", number: 2, title: "The Stair", text: "She climbed fast."),
        FixtureChapter(id: "c3", number: 3, title: "The Landing", text: "Then she stopped."),
      ])
    let model = NovelImportModel(importer: PackageImporter(importer: ContentImporter(stores: harness.stores)) { update })

    await model.open(url: file)

    let review = try #require(model.review)
    #expect(review.isUpdate)
    #expect(review.preview.newCount == 1)
    #expect(review.preview.changedCount == 1)
    #expect(review.preview.sameCount == 1)
  }

  @Test("should refuse to apply a file that changes nothing")
  func shouldRefuseUnchangedFile() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let package = try LibraryHarness.package()
    try await harness.add(package)
    let model = NovelImportModel(importer: PackageImporter(importer: ContentImporter(stores: harness.stores)) { package })

    await model.open(url: file)

    #expect(model.review?.canApply == false)
    #expect(await model.confirm() == nil)
  }

  @Test("should present a project archive's refusal with its code")
  func shouldPresentProjectArchiveRefusal() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let model = NovelImportModel(importer: PackageImporter(importer: ContentImporter(stores: harness.stores)) { throw ReaderImportError.projectArchiveRefused })

    await model.open(url: file)

    #expect(model.phase == .idle)
    #expect(model.failure?.detail == "reader_import.project_archive_refused")
  }

  @Test("should discard the review when cancelled")
  func shouldDiscardOnCancel() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let package = try LibraryHarness.package()
    let model = NovelImportModel(importer: PackageImporter(importer: ContentImporter(stores: harness.stores)) { package })

    await model.open(url: file)
    model.cancel()

    #expect(model.phase == .idle)
    #expect(await model.confirm() == nil)
    #expect(try await !harness.content.hasContent(package.novel))
  }

  @Test("should explain an unreadable file with its own code")
  func shouldExplainUnavailableFile() {
    let presented = ImportErrors.presented(ImportFileError.unavailable)

    #expect(presented.detail == "reader_import.file_unavailable")
  }

  @Test("should refuse a second file while the first is being read")
  func shouldRefuseWhileReading() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let gate = ReadGate()
    let package = try LibraryHarness.package()
    let model = NovelImportModel(
      importer: GatedImporter(importer: ContentImporter(stores: harness.stores), gate: gate, packages: ["a.shadownovel": package]))

    let first = Task { await model.open(url: URL(fileURLWithPath: "/nonexistent/a.shadownovel")) }
    try await LibraryHarness.eventually { model.phase == .reading }
    await model.open(url: URL(fileURLWithPath: "/nonexistent/b.shadownovel"))
    #expect(model.failure?.detail == "reader_import.busy")
    await gate.open()
    await first.value

    #expect(model.review?.novel == package.novel)
    #expect(await gate.arrivals == 1)
  }

  @Test("should replace a review with a file opened during it")
  func shouldReplaceReview() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let gate = ReadGate()
    await gate.open()
    let first = try LibraryHarness.package()
    let second = try LibraryHarness.package(novel: "salt-road", title: "Salt Road")
    let model = NovelImportModel(
      importer: GatedImporter(importer: ContentImporter(stores: harness.stores), gate: gate, packages: ["a.shadownovel": first, "b.shadownovel": second]))

    await model.open(url: URL(fileURLWithPath: "/nonexistent/a.shadownovel"))
    await model.open(url: URL(fileURLWithPath: "/nonexistent/b.shadownovel"))

    #expect(model.review?.novel == second.novel)
    #expect(await model.confirm() == second.novel)
    #expect(try await !harness.content.hasContent(first.novel))
  }
}
