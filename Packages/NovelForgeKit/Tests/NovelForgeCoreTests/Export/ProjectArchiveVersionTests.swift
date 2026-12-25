import Foundation
import ShadowStore
import Testing

@testable import NovelForgeCore

/// Version 1 of `project.json` as the first build wrote it. Every later build must keep importing it, so this text never changes; a new archive version adds its
/// own literal beside it.
@Suite("Project archive versions", TestTimeLimit.standard)
struct ProjectArchiveVersionTests {
  private static let version1 = #"""
    {"appVersion":"1.0","blobs":[],"format":"com.shadow.apps.novelforge.project","generatedAt":"2023-11-14T22:13:20.000Z","kinds":[{"entries":[{"fields":{"archived":false,"auto_keep":null,"brief":null,"content_mode":"standard","cost_tier":"balanced","ending":null,"ending_question":null,"name":"Frozen","opposition":null,"premise":null,"protagonist":null,"reader_promise":null,"theme":null,"themes":null,"title":null,"word_target":null,"writing_style":null},"key":"33333333-3333-4333-8333-333333333333"}],"kind":"nf_novel","shape":"record","syncClass":"general"},{"entries":[{"fields":{"body":null,"goal_met":false,"natural_key":{"novel":"33333333-3333-4333-8333-333333333333","volume":"one"},"objective":null,"ordinal":1,"removed":false,"title":"Book One"},"key":"n:40b19f7aeb1687bd2f77050b8063930e49e7b69c"}],"kind":"nf_volume","shape":"record","syncClass":"general"},{"entries":[{"fields":{"canon":{"approval":null,"body":"One two.","contract":{"claimed_milestones":[],"is_ending":false,"learns":[],"pov":[]},"disclosed":null,"draft_revision":null,"generator":"standard","isolated":false,"knowledge":null,"note":null,"plan_revision":null,"review":null,"summary":null,"title":"Ember","volume":null},"natural_key":{"chapter":1,"novel":"33333333-3333-4333-8333-333333333333"}},"key":"n:08ae35a031b289bd508b54bd571e909c9e060a40","revisions":[]}],"kind":"nf_final_chapter","shape":"revisioned","syncClass":"general"}],"novel":{"id":"33333333-3333-4333-8333-333333333333","name":"Frozen"},"registryVersion":7,"version":1}
    """#

  private let novel = UUID(uuidString: "33333333-3333-4333-8333-333333333333") ?? UUID()

  @Test func shouldImportVersionOneOfTheFile() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "nf-v1-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let archive = directory.appending(path: "frozen.novelforge")
    try ZipWriter.write([ZipEntry(name: ProjectArchiveFile.fileName, data: Data(Self.version1.utf8))]).write(to: archive)

    let contents = try ProjectArchiveReader.read(archive, extractingInto: directory.appending(path: "work"))
    #expect(contents.file.version == 1)
    #expect(contents.count(of: .volume) == 1)
    let store = try NovelForgeStore.open(at: directory.appending(path: "main.sqlite"))
    try await store.importProject(contents)

    let (name, chapters) = try await store.read { transaction in
      guard case .readable(let entry) = try NovelRecord.read(id: novel, in: transaction) else { throw ProjectArchiveError.novelNotFound(novel) }
      return (entry.record.name, try FinalChapterRecord.listing(novel: novel, in: transaction).entries.count)
    }
    #expect(name == "Frozen")
    #expect(chapters == 1)
    #expect(try await store.exportManuscript(novel: novel, includingDrafts: true) == "# Ember\n\nOne two.")
  }

  @Test func shouldKeepEveryKindOfTheCurrentSchemaAttributable() {
    for kind in NovelForgeKind.allCases {
      #expect(NovelForgeSchema.registry[kind.entityKind] != nil, "\(kind.rawValue) is in the registry")
    }
  }
}
