import Foundation
import ShadowReading
import Testing

@testable import NovelForgeCore

/// The reading copy of the `rich-novel` scenario, committed so the reading app's tests import the very file this app writes.
/// `NOVELFORGE_RICH_NOVEL_RECORD=1 swift test --package-path Packages/NovelForgeKit --filter RichNovelExportTests` rewrites it.
@Suite("Rich novel export", TestTimeLimit.standard)
struct RichNovelExportTests {
  private static let recordVariable = "NOVELFORGE_RICH_NOVEL_RECORD"
  private static let fixture = "export/rich-novel.shadownovel"

  @Test func shouldWriteTheCommittedReadingCopy() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "nf-rich-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try NovelForgeStore.open(at: directory.appending(path: "main.sqlite"))
    try await NovelForgeUITestScenario.richNovel.seed(store)
    let novel = try #require(NovelForgeUITestScenario.richNovel.novel)
    let package = try await store.exportPackage(novel: novel, includingDrafts: true, at: Date(timeIntervalSince1970: 1_780_000_000))

    if ProcessInfo.processInfo.environment[Self.recordVariable] == "1" { try package.bytes.write(to: FixtureFile.url(Self.fixture)) }
    let expected = try ZipReading.entries(try FixtureFile.data(Self.fixture))
    let written = try ZipReading.entries(package.bytes)
    #expect(written.map(\.name) == expected.map(\.name))
    #expect(written.map(\.data) == expected.map(\.data), "The export changed. If that is meant, rerun with \(Self.recordVariable)=1 and commit the file.")
    #expect(package.missingImages == 0)
  }

  @Test func shouldKeepTheAuthorsNotesOutOfTheCommittedCopy() throws {
    let manifest = try #require(try ZipReading.entries(try FixtureFile.data(Self.fixture)).first { $0.name == "manifest.json" })
    let text = String(decoding: manifest.data, as: UTF8.self)
    for note in ["signed the twelfth line", "buried under", "cannot be burned", "sold the first page"] { #expect(!text.contains(note)) }
    let decoded = try JSONDecoder().decode(ReadingManifest.self, from: manifest.data)
    #expect(decoded.references?.map(\.kind) == [.item, .location, .faction])
  }
}
