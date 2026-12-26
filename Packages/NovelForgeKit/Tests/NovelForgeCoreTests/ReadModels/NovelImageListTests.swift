import Foundation
import ShadowStore
import Testing

@testable import NovelForgeCore

@Suite("NovelImageList", TestTimeLimit.standard)
struct NovelImageListTests {
  @Test func shouldTellARemovedImageFromOneThatNeverWas() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "nf-image-list-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try NovelForgeStore.open(at: directory.appending(path: "main.sqlite"))
    let novel = UUID()
    _ = try await store.write { transaction in _ = try NovelRecord(id: novel, name: "Ember").create(in: &transaction) }
    let images = try NovelImages(store: store)
    let kept = try await images.put(ImageFixtures.png, in: .scene(chapter: 1), of: novel)
    let removed = try await images.put(ImageFixtures.jpeg, in: .scene(chapter: 1), of: novel)

    try await images.remove(removed)

    let list = try await store.read { transaction in try NovelImageList.load(novel, in: transaction) }
    #expect(list.images.map(\.image) == [kept.image] && list.removed == [removed.image])
    #expect(!list.removed.contains("never-was"))
  }
}
