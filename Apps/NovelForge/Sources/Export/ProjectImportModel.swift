import Foundation
import NovelForgeCore
import Observation
import ShadowAppShell
import ShadowStore

@MainActor
@Observable
final class ProjectImportModel {
  struct Preview: Equatable, Identifiable {
    let novel: UUID
    let title: String
    let chapters: Int
    let characters: Int
    let images: Int
    let missingImages: Int

    var id: UUID { novel }
  }

  private(set) var preview: Preview?
  private(set) var isWorking = false
  private(set) var failure: PresentedError?
  var isChoosing = false
  @ObservationIgnored private var contents: ProjectArchiveContents?
  @ObservationIgnored private let store: VaultStore

  init(store: VaultStore) {
    self.store = store
  }

  func choose(_ url: URL) async {
    guard !isWorking else { return }
    isWorking = true
    defer { isWorking = false }
    discard()
    do {
      let read = try await Self.read(url)
      contents = read
      preview = Preview(
        novel: read.novel, title: read.file.novel.title ?? read.file.novel.name, chapters: read.count(of: .finalChapter), characters: read.count(of: .entity),
        images: read.imageCount,
        missingImages: read.missingImages)
    } catch {
      failure = ExportErrors.presented(error)
    }
  }

  func confirm() async -> UUID? {
    guard !isWorking, let contents else { return nil }
    isWorking = true
    defer { isWorking = false }
    do {
      try await store.importProject(contents)
      discard()
      return contents.novel
    } catch {
      failure = ExportErrors.presented(error)
      discard()
      return nil
    }
  }

  func cancel() { discard() }

  func dismissFailure() { failure = nil }

  private func discard() {
    contents = nil
    preview = nil
    try? FileManager.default.removeItem(at: Self.directory)
  }

  private nonisolated static var directory: URL {
    FileManager.default.temporaryDirectory.appending(path: "\(AppIdentity.novelForge.id).imports", directoryHint: .isDirectory)
  }

  @concurrent
  private static func read(_ url: URL) async throws -> ProjectArchiveContents {
    let work = directory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    let copy = work.appending(path: "archive.zip", directoryHint: .notDirectory)
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    var coordination: NSError?
    var failure: (any Error)?
    NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordination) { readable in
      do {
        try FileManager.default.copyItem(at: readable, to: copy)
      } catch {
        failure = error
      }
    }
    if let failure = coordination ?? failure { throw ProjectArchiveError.file(failure.localizedDescription) }
    defer { try? FileManager.default.removeItem(at: copy) }
    return try ProjectArchiveReader.read(copy, extractingInto: work.appending(path: "blobs", directoryHint: .isDirectory))
  }
}
