import Foundation
import NovelForgeCore
import ShadowAppShell
import ShadowStore
import ShadowTestSupport
import Testing

@testable import NovelForge

@MainActor
@Suite("ExportModel", TestTimeLimit.standard)
struct ExportModelTests {
  @Test("should export the manuscript as the bytes the core produces")
  func exportsTheManuscript() async throws {
    let world = try await AmendWorld.make()
    try await world.final(1, title: "One", body: "First chapter.")
    try await world.final(2, title: "Two", body: "Second chapter.")
    let model = ExportModel(context: world.context)

    await model.choose(.manuscript, title: "Ashfall")
    #expect(model.isShowingOptions && !model.isExporting && model.options?.chapters == 2)
    await model.confirmOptions()
    #expect(!model.isShowingOptions && !model.isExporting, "the save panel waits until the options sheet has closed")
    model.optionsClosed()

    let expected = try await world.store.exportManuscript(novel: world.novel, includingDrafts: true)
    #expect(model.prepared?.document.data == Data(expected.utf8) && model.isExporting && model.prepared?.filename == "Ashfall.md")
    #expect(expected.contains("First chapter.") && expected.contains("Second chapter."))
    model.finish()
    #expect(!model.isExporting && model.prepared == nil)
  }

  @Test("should export the .shadownovel package as the core's bytes under the core's filename")
  func exportsThePackage() async throws {
    let world = try await AmendWorld.make()
    try await world.final(1, title: "One", body: "First chapter.")
    let model = ExportModel(context: world.context)

    let date = Date(timeIntervalSince1970: 1_790_000_000)
    await model.choose(.package, title: "Ashfall")
    await model.confirmOptions(at: date)
    model.optionsClosed()

    let package = try await world.store.exportPackage(novel: world.novel, includingDrafts: true, at: date)
    #expect(model.prepared?.document.data == package.bytes && model.prepared?.filename == package.filename && model.prepared?.type == ExportDocument.novelPackage)
  }

  @Test("should refuse a novel with nothing to export with EXP_001 and its headline")
  func refusesAnEmptyNovel() async throws {
    let world = try await AmendWorld.make()
    let model = ExportModel(context: world.context)

    await model.choose(.package, title: "Ashfall")

    #expect(!model.isShowingOptions && !model.isExporting && model.failure?.detail == "EXP_001" && model.failure?.headline == ExportErrors.headline(code: "EXP_001"))
    model.dismissFailure()
    #expect(model.failure == nil)
  }

  @Test("should refuse a manuscript with no chapters instead of saving an empty file")
  func refusesAnEmptyManuscript() async throws {
    let world = try await AmendWorld.make()
    let model = ExportModel(context: world.context)

    await model.choose(.manuscript, title: "Ashfall")

    #expect(!model.isShowingOptions && !model.isExporting && model.prepared == nil)
    #expect(model.failure?.detail == "EXP_001" && model.failure?.headline == ExportErrors.headline(code: "EXP_001"))
  }

  @Test("should count the drafts before saving and leave them out when the author turns them off")
  func leavesTheDraftsOut() async throws {
    let world = try await AmendWorld.make()
    try await world.draft("Only a draft.")
    try await world.final(2, title: "Two", body: "Second chapter.")
    let model = ExportModel(context: world.context)

    await model.choose(.manuscript, title: "Ashfall")
    #expect(model.options?.chapters == 2)
    model.options?.includesDrafts = false
    #expect(model.options?.chapters == 1)
    await model.confirmOptions()
    model.optionsClosed()

    let text = String(decoding: try #require(model.prepared?.document.data), as: UTF8.self)
    #expect(text.contains("Second chapter.") && !text.contains("Only a draft."))
  }

  @Test("should open no save panel when the options are cancelled")
  func cancelsTheOptions() async throws {
    let world = try await AmendWorld.make()
    try await world.final()
    let model = ExportModel(context: world.context)

    await model.choose(.manuscript, title: "Ashfall")
    model.isShowingOptions = false
    model.optionsClosed()

    #expect(!model.isExporting && model.prepared == nil && model.failure == nil)
  }

  @Test("should make a safe file name from a title")
  func namesTheFile() {
    #expect(ExportModel.filename("A/B: C?", extension: "md") == "A B C.md")
    #expect(ExportModel.filename("  ", extension: "md") == "Novel.md")
  }

  @Test("should write nothing to the library while exporting")
  func exportsWithoutWriting() async throws {
    let world = try await AmendWorld.make()
    try await world.final()
    let before = try await Self.states(of: world.store)
    let model = ExportModel(context: world.context)

    for kind in [ExportModel.Kind.manuscript, .package] {
      model.finish()
      await model.choose(kind, title: "Ashfall")
      await model.confirmOptions()
      model.optionsClosed()
    }

    #expect(model.prepared?.type == ExportDocument.novelPackage)
    #expect(try await Self.states(of: world.store) == before)
  }

  private static func states(of store: VaultStore) async throws -> [[EntityRef: EntityState]] {
    let kinds = store.registry.schemas.map(\.kind).sorted { $0.rawValue < $1.rawValue }
    return try await store.read { transaction in
      try kinds.map { kind in Dictionary(uniqueKeysWithValues: try transaction.states(ofKind: kind, scope: .vault).map { ($0.ref, $0.state) }) }
    }
  }
}
