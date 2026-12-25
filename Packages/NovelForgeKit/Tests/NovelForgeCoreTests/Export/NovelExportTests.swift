import Foundation
import ShadowCore
import ShadowReading
import ShadowStore
import Testing

@testable import NovelForgeCore

private struct ExportFixture: Decodable {
  struct Novel: Decodable {
    let id: UUID
    let name: String
    let title: String?
    let brief: String?
    let premise: String?
    let themes: [String]?
  }

  struct Amendment: Decodable {
    let title: String?
    let content: String
  }

  struct Final: Decodable {
    let number: Int
    let title: String?
    let content: String
    let amendment: Amendment?
  }

  struct Draft: Decodable {
    let chapter: Int
    let title: String?
    let body: String
    let status: String
  }

  struct File: Decodable {
    let name: String
    let text: String
  }

  struct Package: Decodable {
    let error: String?
    let id: String?
    let filename: String?
    let chapterCount: Int?
    let manifest: String?
    let files: [File]?
  }

  struct Expected: Decodable {
    let manuscript: String
    let package: Package
  }

  struct Case: Decodable {
    let name: String
    let novel: Novel
    let finals: [Final]
    let drafts: [Draft]
    let expected: Expected
  }

  let cases: [Case]
}

@Suite("Novel export", TestTimeLimit.standard)
struct NovelExportTests {
  private let cases = (try? FixtureFile.decode(ExportFixture.self, from: "export/export.json").cases) ?? []

  @Test func shouldLoadTheReferenceCases() {
    #expect(cases.count == 6)
  }

  @Test func shouldMatchTheReferenceManuscriptAndPackage() async throws {
    for entry in cases {
      let store = try Projection.store(try Projection.reconciler())
      try await seed(entry, in: store)
      let manuscript = try await store.exportManuscript(novel: entry.novel.id, includingDrafts: false)
      #expect(manuscript == entry.expected.manuscript, "\(entry.name): manuscript")

      let expected = entry.expected.package
      if let code = expected.error {
        do {
          _ = try await store.exportPackage(novel: entry.novel.id, includingDrafts: true)
          Issue.record("\(entry.name): the package should be refused with \(code)")
        } catch {
          #expect(error.code == code, "\(entry.name): error")
        }
        continue
      }

      let package = try await store.exportPackage(novel: entry.novel.id, includingDrafts: true)
      #expect(package.id == expected.id, "\(entry.name): id")
      #expect(package.filename == expected.filename, "\(entry.name): filename")
      #expect(package.chapterCount == expected.chapterCount, "\(entry.name): chapter count")
      let archive = try ZipReading.entries(package.bytes)
      let chapters = archive.filter { $0.name.hasPrefix("chapters/") }
      let expectedChapters = expected.files?.filter { $0.name.hasPrefix("chapters/") } ?? []
      #expect(chapters.map(\.name) == expectedChapters.map(\.name), "\(entry.name): chapter file names and order")
      #expect(chapters.map { String(decoding: $0.data, as: UTF8.self) } == expectedChapters.map(\.text), "\(entry.name): chapter file bytes")
      #expect(archive.last?.name == "manifest.json")
      #expect(package.files == archive.map(\.name))
      let manifest = try JSONDecoder().decode(ReadingManifest.self, from: Data(package.manifest.utf8))
      #expect(manifest.format == ReadingManifest.format && manifest.version == ReadingManifest.currentVersion, "\(entry.name): format")
      #expect(manifest.novel.id == expected.id, "\(entry.name): manifest id")
      #expect(manifest.chapters.map(\.file) == expectedChapters.map(\.name), "\(entry.name): manifest chapters")
    }
  }

  @Test func shouldWriteTheSamePackageBytesEachTime() async throws {
    let entry = try #require(cases.first { $0.name == "many chapters" })
    let store = try Projection.store(try Projection.reconciler())
    try await seed(entry, in: store)
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let first = try await store.exportPackage(novel: entry.novel.id, includingDrafts: true, at: date)
    let second = try await store.exportPackage(novel: entry.novel.id, includingDrafts: true, at: date)
    #expect(first.bytes == second.bytes)
    #expect(first.chapterCount == 122)
  }

  @Test func shouldRefuseANovelThatDoesNotExist() async throws {
    let store = try Projection.store(try Projection.reconciler())
    let missing = UUID()
    await #expect(throws: ExportError.novelNotFound(missing)) { try await store.exportPackage(novel: missing, includingDrafts: true) }
  }

  @Test func shouldRefuseToExportWhileAFinalChapterCannotBeRead() async throws {
    let novel = UUID()
    let store = try Projection.store(try Projection.reconciler(), allowingFaults: true)
    _ = try await Projection.write(store) { transaction in
      _ = try NovelRecord(id: novel, name: "Ember").create(in: &transaction)
      _ = try FinalChapterRecord(novel: novel, chapter: 1, canon: Canon(body: "One.")).finalize(in: &transaction)
    }
    let key = try NovelForgeKey.finalChapterKey(novel: novel, chapter: 2)
    try await Projection.set(key.ref, [CommonField.naturalKey.rawValue: key.stored, FinalChapterField.canon.rawValue: .string("unreadable")], in: store)
    await #expect(throws: ExportError.unreadableChapters(count: 1)) { try await store.exportManuscript(novel: novel, includingDrafts: true) }
    await #expect(throws: ExportError.unreadableChapters(count: 1)) { try await store.exportPackage(novel: novel, includingDrafts: true) }
  }

  @Test func shouldJoinChaptersWithARuleAndNameUntitledOnes() {
    let chapters = [ExportChapter(number: 2, title: nil, content: "Two."), ExportChapter(number: 1, title: "One", content: "One.")]
    #expect(Manuscript.markdown(of: chapters) == "# One\n\nOne.\n\n---\n\n# Chapter 2\n\nTwo.")
    #expect(Manuscript.markdown(of: []) == "")
  }

  @Test func shouldTreatABlankTitleAsNoTitle() {
    #expect(Manuscript.markdown(of: [ExportChapter(number: 3, title: "  ", content: "Three.")]) == "# Chapter 3\n\nThree.")
  }

  @Test func shouldAddOnlyWrittenDraftsOfUnfinishedChapters() async throws {
    let book = try await ChapterBook.make()
    try await book.finalized(through: 1)
    try await book.save(2, "Two.", title: "Second", base: nil)
    try await book.save(3, "  ", title: "Third", base: nil)
    let count = try await book.store.exportChapterCount(novel: book.novel)
    #expect(count == ExportChapterCount(finals: 1, drafts: 1))
    #expect(count.total(includingDrafts: true) == 2)
    #expect(count.total(includingDrafts: false) == 1)
    #expect(try await book.store.exportManuscript(novel: book.novel, includingDrafts: false) == "# Chapter 1\n\nThe tide turns.")
    #expect(try await book.store.exportManuscript(novel: book.novel, includingDrafts: true) == "# Chapter 1\n\nThe tide turns.\n\n---\n\n# Second\n\nTwo.")
    #expect(try await book.store.exportPackage(novel: book.novel, includingDrafts: false).chapterCount == 1)
    #expect(try await book.store.exportPackage(novel: book.novel, includingDrafts: true).chapterCount == 2)
  }

  @Test func shouldRefuseAReadingCopyOfDraftsOnlyWhenDraftsAreLeftOut() async throws {
    let book = try await ChapterBook.make()
    try await book.draft(1)
    await #expect(throws: ExportError.noChapters) { try await book.store.exportPackage(novel: book.novel, includingDrafts: false) }
    #expect(try await book.store.exportPackage(novel: book.novel, includingDrafts: true).chapterCount == 1)
  }

  private func seed(_ entry: ExportFixture.Case, in store: VaultStore) async throws {
    let novel = entry.novel
    _ = try await Projection.write(store) { transaction in
      _ = try NovelRecord(id: novel.id, name: novel.name, title: novel.title, brief: novel.brief, premise: novel.premise, themes: novel.themes).create(in: &transaction)
      for final in entry.finals {
        let canon = Canon(title: final.title, body: final.content)
        _ = try FinalChapterRecord(novel: novel.id, chapter: final.number, canon: canon).finalize(in: &transaction)
      }
      for draft in entry.drafts {
        let content = DraftContent(title: draft.title, body: draft.body, source: .known(.generated))
        _ = try DraftRecord(novel: novel.id, chapter: draft.chapter, content: content).create(in: &transaction)
      }
    }
    _ = try await Projection.write(store) { transaction in
      for final in entry.finals {
        guard let amendment = final.amendment else { continue }
        try FinalChapters.amend(novel: novel.id, chapter: final.number, ChapterAmendment(content: amendment.content, title: amendment.title), in: &transaction)
      }
    }
  }
}
