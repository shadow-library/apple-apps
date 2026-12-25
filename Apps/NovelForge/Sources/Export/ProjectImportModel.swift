import Foundation
import NovelForgeCore
import Observation
import ShadowAppShell
import ShadowStore

@MainActor
@Observable
final class ProjectImportModel {
  struct Preview: Identifiable, Sendable {
    let contents: ProjectArchiveContents
    fileprivate let work: URL

    var id: URL { work }
    var novel: UUID { contents.novel }
    var title: String { contents.file.novel.title ?? contents.file.novel.name }
    var chapters: Int { contents.count(of: .finalChapter) }
    var drafts: Int { contents.draftChapters }
    var entries: Int { contents.count(of: .entity) }
    var images: Int { contents.imageCount }
    var missingImages: Int { contents.missingImages }
  }

  private(set) var preview: Preview?
  private(set) var isWorking = false
  private(set) var failure: PresentedError?
  var isChoosing = false
  @ObservationIgnored private var closed: URL?
  @ObservationIgnored private let store: VaultStore

  init(store: VaultStore) {
    self.store = store
  }

  func choose(_ url: URL) async {
    guard !isWorking else { return }
    isWorking = true
    defer { isWorking = false }
    if let closed { Self.discard(closed) }
    closed = nil
    let work = Self.directory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    do {
      let contents = try await Self.read(url, in: work)
      try await store.requireNoProject(contents.novel)
      preview = Preview(contents: contents, work: work)
    } catch {
      Self.discard(work)
      failure = ExportErrors.presented(error)
    }
  }

  /// Takes the preview its dialog shows: closing the dialog clears `preview` before the button's action runs.
  func confirm(_ preview: Preview) async -> UUID? {
    guard !isWorking else { return nil }
    isWorking = true
    defer {
      isWorking = false
      Self.discard(preview.work)
    }
    self.preview = nil
    do {
      try await store.importProject(preview.contents)
      return preview.novel
    } catch {
      failure = ExportErrors.presented(error)
      return nil
    }
  }

  func dialogClosed() {
    closed = preview?.work ?? closed
    preview = nil
  }

  func cancel(_ preview: Preview) {
    self.preview = nil
    Self.discard(preview.work)
  }

  func dismissFailure() { failure = nil }

  private nonisolated static func discard(_ work: URL) {
    try? FileManager.default.removeItem(at: work)
  }

  private nonisolated static var directory: URL {
    FileManager.default.temporaryDirectory.appending(path: "\(AppIdentity.novelForge.id).imports", directoryHint: .isDirectory)
  }

  @concurrent
  private static func read(_ url: URL, in work: URL) async throws -> ProjectArchiveContents {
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
