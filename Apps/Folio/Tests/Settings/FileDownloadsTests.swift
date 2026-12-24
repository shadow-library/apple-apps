import FolioCore
import Foundation
import ShadowCore
import ShadowSync
import Synchronization
import Testing

@testable import Folio

@MainActor
@Suite("FileDownloads", TestTimeLimit.quick)
struct FileDownloadsTests {
  /// Files somewhere else, and what asking for each of them does.
  private nonisolated final class Shelf: Sendable {
    private let state: Mutex<(missing: [FileReference], asked: [BlobID])>
    let answer: @Sendable (FileReference) throws -> Void

    init(_ count: Int, answer: @escaping @Sendable (FileReference) throws -> Void = { _ in }) {
      state = Mutex(((0..<count).map { FileReference(blob: .random(), name: "\($0)", type: "public.data", bytes: ($0 + 1) * 10) }, []))
      self.answer = answer
    }

    var missing: [FileReference] { state.withLock { $0.missing } }
    var asked: Int { state.withLock { $0.asked.count } }

    func fetch(_ file: FileReference) throws {
      state.withLock { $0.asked.append(file.blob) }
      try answer(file)
      state.withLock { state in state.missing.removeAll { $0.blob == file.blob } }
    }
  }

  private func downloads(_ shelf: Shelf) -> FileDownloads {
    FileDownloads {
      shelf.missing
    } fetch: {
      try shelf.fetch($0)
    }
  }

  private func run(_ downloads: FileDownloads) async throws {
    await downloads.look()
    downloads.start()
    downloads.start()
    try await LibraryBench.until { !downloads.isRunning }
  }

  @Test("should bring every file once and say so")
  func shouldBringEveryFile() async throws {
    let shelf = Shelf(20)
    let downloads = downloads(shelf)
    await downloads.look()
    #expect(downloads.missing?.count == 20 && downloads.missingBytes == 2100)
    try await run(downloads)
    #expect(shelf.asked == 20 && downloads.problem == nil)
    try await LibraryBench.until { downloads.missing == [] }
  }

  @Test("should ask no further once there is nowhere to ask")
  func shouldStopWithoutAStorage() async throws {
    let shelf = Shelf(50) { _ in throw AttachmentError.syncOff }
    let downloads = downloads(shelf)
    try await run(downloads)
    #expect(downloads.problem == .unreachable && shelf.asked <= 3)
  }

  @Test("should go on past files no device has sent, and count them")
  func shouldGoOnPastAbsentFiles() async throws {
    let shelf = Shelf(10) { file in if file.bytes <= 40 { throw AttachmentError.missing } }
    let downloads = downloads(shelf)
    try await run(downloads)
    #expect(downloads.problem == .absent(4) && shelf.asked == 10)
    try await LibraryBench.until { downloads.missing?.count == 4 }
  }

  @Test("should give up on a storage that fails again and again")
  func shouldGiveUpOnAFailingStorage() async throws {
    let shelf = Shelf(50) { _ in throw CocoaError(.fileReadUnknown) }
    let downloads = downloads(shelf)
    try await run(downloads)
    guard case .failed = downloads.problem else {
      Issue.record("the failure was not told")
      return
    }
    #expect(shelf.asked < 10)
  }

  @Test("should keep what came when the owner stops it")
  func shouldStop() async throws {
    let files = (0..<8).map { FileReference(blob: .random(), name: "\($0)", type: "public.data", bytes: 10) }
    let downloads = FileDownloads {
      files
    } fetch: { _ in
      try await Task.sleep(for: .seconds(60))
    }
    await downloads.look()
    downloads.start()
    #expect(downloads.progress == FileDownloads.Progress(total: 8, totalBytes: 80))
    downloads.stop()
    try await LibraryBench.until { !downloads.isRunning }
    #expect(downloads.missing?.count == 8 && downloads.problem == nil)
  }
}
