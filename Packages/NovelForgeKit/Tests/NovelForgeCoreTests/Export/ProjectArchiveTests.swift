import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import Testing

@testable import NovelForgeCore

@Suite("Project archive", TestTimeLimit.standard)
struct ProjectArchiveTests {
  private struct Vault {
    let directory: URL
    let store: VaultStore

    init() throws {
      directory = FileManager.default.temporaryDirectory.appending(path: "nf-archive-\(UUID().uuidString)", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      store = try NovelForgeStore.open(at: directory.appending(path: "main.sqlite"))
    }

    func remove() { try? FileManager.default.removeItem(at: directory) }
  }

  private let novel = UUID(uuidString: "11111111-1111-4111-8111-111111111111") ?? UUID()
  private let other = UUID(uuidString: "22222222-2222-4222-8222-222222222222") ?? UUID()
  private let date = Date(timeIntervalSince1970: 1_700_000_000)

  private func seed(_ id: UUID, name: String, in store: VaultStore) async throws {
    _ = try await store.write { transaction in
      _ = try NovelRecord(id: id, name: name, title: "\(name) Title", brief: "A brief", themes: ["loss"]).create(in: &transaction)
      _ = try EntityRecord(novel: id, entity: "aria", type: .known(.character), name: "Aria", appearance: "Tall, silver-haired").create(in: &transaction)
      _ = try EntityRecord(novel: id, entity: "veil", type: .known(.character), name: "Veil", wikiVisibility: .known(.hidden)).create(in: &transaction)
      _ = try VolumeRecord(novel: id, volume: "one", ordinal: 1, title: "Book One").create(in: &transaction)
      _ = try FinalChapterRecord(novel: id, chapter: 1, canon: Canon(title: "Ember", body: "One two three.", summary: "Start")).finalize(in: &transaction)
      _ = try FinalChapterRecord(novel: id, chapter: 2, canon: Canon(title: "Ash", body: "Four five.")).finalize(in: &transaction)
    }
    _ = try await store.createChatSession(novel: id)
    let images = try NovelImages(store: store)
    try await images.put(ImageFixtures.png, in: .cover, of: id)
    try await images.put(ImageFixtures.jpeg, in: .entity("aria"), of: id, caption: "Young")
    try await images.put(ImageFixtures.gif, in: .entity("aria"), of: id, caption: "Older")
    try await images.put(ImageFixtures.png, in: .scene(chapter: 2), of: id, caption: "The fire")
  }

  private func decode(_ archive: ProjectArchive) throws -> ProjectArchiveFile {
    let entry = try #require(try ZipReading.entries(archive.bytes).first { $0.name == ProjectArchiveFile.fileName })
    return try JSONDecoder().decode(ProjectArchiveFile.self, from: entry.data)
  }

  private func write(_ archive: ProjectArchive, in directory: URL) throws -> URL {
    let url = directory.appending(path: archive.filename)
    try archive.bytes.write(to: url)
    return url
  }

  @Test func shouldRestoreAProjectIntoAnotherVaultAsItWas() async throws {
    let source = try Vault()
    let target = try Vault()
    defer {
      source.remove()
      target.remove()
    }
    try await seed(novel, name: "Ember", in: source.store)
    try await seed(other, name: "Other", in: target.store)

    let archive = try await source.store.exportProject(novel: novel, appVersion: "1.0", at: date)
    #expect(archive.imageCount == 4)
    #expect(archive.missingImages == 0)
    let contents = try ProjectArchiveReader.read(try write(archive, in: source.directory), extractingInto: target.directory.appending(path: "work"))
    #expect(contents.imageCount == 4)
    try await target.store.importProject(contents)

    let restored = try await target.store.exportProject(novel: novel, appVersion: "1.0", at: date)
    #expect(try decode(restored).kinds == decode(archive).kinds)
    #expect(try decode(restored).blobs.map(\.id).sorted() == decode(archive).blobs.map(\.id).sorted())

    let images = try NovelImages(store: target.store)
    let held = try await images.images(of: novel)
    #expect(held.count == 4)
    for image in held {
      let url = try #require(image.localURL)
      #expect(ImageContentType(sniffing: try Data(contentsOf: url)) != nil)
    }
    let otherImages = try await images.images(of: other)
    #expect(otherImages.count == 4)
  }

  @Test func shouldCarryEveryKindOfPictureAndItsPlaceInTheText() async throws {
    let source = try Vault()
    let target = try Vault()
    defer {
      source.remove()
      target.remove()
    }
    try await NovelForgeUITestScenario.richNovel.seed(source.store)
    let rich = try #require(NovelForgeUITestScenario.richNovel.novel)
    let archive = try await source.store.exportProject(novel: rich, appVersion: "1.0", at: date)
    let contents = try ProjectArchiveReader.read(try write(archive, in: source.directory), extractingInto: target.directory.appending(path: "work"))
    try await target.store.importProject(contents)

    let before = try await source.store.exportPackage(novel: rich, includingDrafts: true, at: date)
    let after = try await target.store.exportPackage(novel: rich, includingDrafts: true, at: date)
    #expect(try ZipReading.entries(after.bytes).map(\.data) == ZipReading.entries(before.bytes).map(\.data))
    #expect(after.missingImages == 0)
  }

  @Test func shouldShowAnImportedProjectInTheLibraryAndItsOverview() async throws {
    let source = try Vault()
    let target = try Vault()
    defer {
      source.remove()
      target.remove()
    }
    try await seed(novel, name: "Ember", in: source.store)
    let archive = try await source.store.exportProject(novel: novel, appVersion: "1.0", at: date)
    let contents = try ProjectArchiveReader.read(try write(archive, in: source.directory), extractingInto: target.directory.appending(path: "work"))
    try await target.store.importProject(contents)

    let list = try await target.store.load(LibraryList.self)
    #expect(list.novels.map(\.novel.id) == [novel])
    let overview = try await target.store.load(NovelOverview.self, novel)
    guard case .present = overview.presence else {
      Issue.record("the imported novel is not present in its overview")
      return
    }
    #expect(overview.chapters.value?.finals == 2)
    #expect(try await target.store.exportManuscript(novel: novel, includingDrafts: true) == "# Ember\n\nOne two three.\n\n---\n\n# Ash\n\nFour five.")
  }

  @Test func shouldKeepTheProjectsOwnRecordsOnly() async throws {
    let vault = try Vault()
    defer { vault.remove() }
    try await seed(novel, name: "Ember", in: vault.store)
    try await seed(other, name: "Other", in: vault.store)
    let file = try decode(try await vault.store.exportProject(novel: novel, appVersion: "1.0", at: date))
    let kinds = Set(file.kinds.map(\.kind))
    #expect(kinds == Set(NovelForgeKind.allCases.map(\.rawValue)))
    for entry in file.kinds.flatMap(\.entries) where entry.fields?["natural_key"] != nil {
      guard case .object(let key)? = entry.fields?["natural_key"] else { continue }
      #expect(key["novel"]?.stringValue == novel.uuidString.lowercased())
    }
    #expect(file.kinds.first { $0.kind == NovelForgeKind.novel.rawValue }?.entries.count == 1)
    #expect(file.kinds.first { $0.kind == NovelForgeKind.chatSession.rawValue }?.entries.count == 1)
  }

  @Test func shouldCountTheWrittenDraftsOfAnArchive() async throws {
    let vault = try Vault()
    defer { vault.remove() }
    try await seed(novel, name: "Ember", in: vault.store)
    let id = novel
    _ = try await vault.store.write { transaction in
      for (chapter, body) in [(2, "An older draft."), (3, "Three."), (4, " \n")] {
        _ = try DraftRecord(novel: id, chapter: chapter, content: DraftContent(body: body, source: .known(.handEdited))).create(in: &transaction)
      }
    }
    let archive = try await vault.store.exportProject(novel: novel, appVersion: "1.0", at: date)
    let contents = try ProjectArchiveReader.read(try write(archive, in: vault.directory), extractingInto: vault.directory.appending(path: "work"))
    #expect(contents.count(of: .finalChapter) == 2)
    #expect(contents.draftChapters == 1)
  }

  @Test func shouldRefuseAProjectThatIsAlreadyInTheLibrary() async throws {
    let vault = try Vault()
    defer { vault.remove() }
    try await seed(novel, name: "Ember", in: vault.store)
    let archive = try await vault.store.exportProject(novel: novel, appVersion: "1.0", at: date)
    let contents = try ProjectArchiveReader.read(try write(archive, in: vault.directory), extractingInto: vault.directory.appending(path: "work"))
    await #expect(throws: ProjectArchiveError.novelAlreadyHere(novel)) { try await vault.store.importProject(contents) }
  }

  @Test func shouldLeaveOutAnImageThisDeviceDoesNotHold() async throws {
    let vault = try Vault()
    defer { vault.remove() }
    try await seed(novel, name: "Ember", in: vault.store)
    let images = try NovelImages(store: vault.store)
    let cover = try #require(try await images.images(of: novel).first { $0.role == .cover })
    try FileManager.default.removeItem(at: try #require(cover.localURL))
    let archive = try await vault.store.exportProject(novel: novel, appVersion: "1.0", at: date)
    #expect(archive.missingImages == 1)
    #expect(archive.imageCount == 3)
    let listed = try decode(archive).blobs
    #expect(listed.count == 4 && listed.filter { $0.file == nil }.count == 1)
  }

  @Test func shouldReadAnArchiveAFutureBuildAddedMembersTo() async throws {
    let source = try Vault()
    let target = try Vault()
    defer {
      source.remove()
      target.remove()
    }
    try await seed(novel, name: "Ember", in: source.store)
    let archive = try await source.store.exportProject(novel: novel, appVersion: "1.0", at: date)
    let rewritten = try rewrite(archive) { json in
      json["futureSection"] = ["anything": true]
      var kinds = json["kinds"] as? [[String: Any]] ?? []
      kinds[0]["futureMember"] = 1
      json["kinds"] = kinds
    }
    let contents = try ProjectArchiveReader.read(try write(rewritten, in: source.directory), extractingInto: target.directory.appending(path: "work"))
    try await target.store.importProject(contents)
    #expect(try await NovelImages(store: target.store).images(of: novel).count == 4)
  }

  @Test func shouldRefuseANewerArchiveBeforeWritingAnything() async throws {
    let source = try Vault()
    defer { source.remove() }
    try await seed(novel, name: "Ember", in: source.store)
    let archive = try await source.store.exportProject(novel: novel, appVersion: "1.0", at: date)
    let newerFile = try rewrite(archive) { $0["version"] = ProjectArchiveFile.currentVersion + 1 }
    #expect(throws: ProjectArchiveError.newerVersion(ProjectArchiveFile.currentVersion + 1)) {
      try ProjectArchiveReader.read(try write(newerFile, in: source.directory), extractingInto: source.directory.appending(path: "w1"))
    }
    let newerRecords = try rewrite(archive) { $0["registryVersion"] = NovelForgeSchema.version + 1 }
    #expect(throws: ProjectArchiveError.newerRecords(NovelForgeSchema.version + 1)) {
      try ProjectArchiveReader.read(try write(newerRecords, in: source.directory), extractingInto: source.directory.appending(path: "w2"))
    }
  }

  @Test func shouldRefuseAFileThatIsNotAProject() throws {
    let vault = try Vault()
    defer { vault.remove() }
    let url = vault.directory.appending(path: "x.zip")
    try Data("not a zip".utf8).write(to: url)
    #expect(throws: ProjectArchiveError.self) { try ProjectArchiveReader.read(url, extractingInto: vault.directory.appending(path: "w")) }
    let empty = vault.directory.appending(path: "empty.zip")
    try ZipWriter.write([ZipEntry(name: "readme.txt", data: Data("hi".utf8))]).write(to: empty)
    #expect(throws: ProjectArchiveError.notAnArchive) { try ProjectArchiveReader.read(empty, extractingInto: vault.directory.appending(path: "w2")) }
  }

  @Test func shouldRefuseARecordOfAnotherProject() async throws {
    let source = try Vault()
    defer { source.remove() }
    try await seed(novel, name: "Ember", in: source.store)
    let archive = try await source.store.exportProject(novel: novel, appVersion: "1.0", at: date)
    let forged = try rewrite(archive) { json in
      var kinds = json["kinds"] as? [[String: Any]] ?? []
      for index in kinds.indices where kinds[index]["kind"] as? String == NovelForgeKind.volume.rawValue {
        var entries = kinds[index]["entries"] as? [[String: Any]] ?? []
        var fields = entries[0]["fields"] as? [String: Any] ?? [:]
        var key = fields["natural_key"] as? [String: Any] ?? [:]
        key["novel"] = other.uuidString.lowercased()
        fields["natural_key"] = key
        entries[0]["fields"] = fields
        kinds[index]["entries"] = entries
      }
      json["kinds"] = kinds
    }
    #expect(throws: ProjectArchiveError.self) {
      try ProjectArchiveReader.read(try write(forged, in: source.directory), extractingInto: source.directory.appending(path: "w"))
    }
  }

  private func rewrite(_ archive: ProjectArchive, _ change: (inout [String: Any]) -> Void) throws -> ProjectArchive {
    var entries = try ZipReading.entries(archive.bytes)
    let index = try #require(entries.firstIndex { $0.name == ProjectArchiveFile.fileName })
    var json = try #require(try JSONSerialization.jsonObject(with: entries[index].data) as? [String: Any])
    change(&json)
    entries[index] = ZipEntry(name: ProjectArchiveFile.fileName, data: try JSONSerialization.data(withJSONObject: json))
    return ProjectArchive(
      filename: archive.filename, bytes: try ZipWriter.write(entries), records: archive.records, imageCount: archive.imageCount, missingImages: archive.missingImages)
  }
}
