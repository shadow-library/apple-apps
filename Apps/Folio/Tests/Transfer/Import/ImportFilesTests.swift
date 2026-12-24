import Foundation
import Testing

@testable import Folio

@Suite("ImportFiles", TestTimeLimit.quick)
struct ImportFilesTests {
  @Test("should delete the copy of a dropped file with its folder once nobody needs it, and never the owner's own file")
  func shouldDeleteCopies() throws {
    let files = FileManager.default
    let own = files.temporaryDirectory.appending(path: "import-own-\(UUID().uuidString).md", directoryHint: .notDirectory)
    let folder = files.temporaryDirectory.appending(path: "Dropped/\(UUID().uuidString)", directoryHint: .isDirectory)
    let dropped = folder.appending(path: "Dropped.md", directoryHint: .notDirectory)
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    for url in [own, dropped] { try Data("Text".utf8).write(to: url) }
    defer { try? files.removeItem(at: own) }
    var held: ImportFiles? = ImportFiles([own, dropped])
    #expect(held?.urls == [own, dropped])
    #expect(files.fileExists(atPath: dropped.path(percentEncoded: false)))
    held = nil
    #expect(!files.fileExists(atPath: folder.path(percentEncoded: false)))
    #expect(files.fileExists(atPath: own.path(percentEncoded: false)))
  }

  @Test("should take only files in the system's inbox for copies the app may delete")
  func shouldKnowTheInbox() {
    let inbox = URL.documentsDirectory.appending(path: "Inbox/Mail.zip", directoryHint: .notDirectory)
    #expect(ImportFiles.copy(holding: inbox)?.lastPathComponent == "Mail.zip")
    #expect(ImportFiles.copy(holding: URL.documentsDirectory.appending(path: "Mail.zip", directoryHint: .notDirectory)) == nil)
    #expect(ImportFiles.copy(holding: URL.documentsDirectory.appending(path: "Inbox/Folder/Mail.zip", directoryHint: .notDirectory)) == nil)
  }

  @Test("should clear what a killed run left, and keep a file that was handed over today")
  func shouldClearLeftovers() throws {
    let files = FileManager.default
    let folder = files.temporaryDirectory.appending(path: "import-leftovers-\(UUID().uuidString)", directoryHint: .isDirectory)
    let dropped = folder.appending(path: "Dropped", directoryHint: .isDirectory)
    let inbox = folder.appending(path: "Inbox", directoryHint: .isDirectory)
    for url in [dropped, inbox] { try files.createDirectory(at: url, withIntermediateDirectories: true) }
    defer { try? files.removeItem(at: folder) }
    for url in [dropped.appending(path: "Dropped.md"), inbox.appending(path: "New.zip")] { try Data("Text".utf8).write(to: url) }
    ImportFiles.clearLeftovers(dropped: dropped, inbox: inbox)
    #expect(!files.fileExists(atPath: dropped.path(percentEncoded: false)))
    #expect(try files.contentsOfDirectory(atPath: inbox.path(percentEncoded: false)) == ["New.zip"])
    ImportFiles.clearLeftovers(dropped: dropped, inbox: inbox, now: .now.addingTimeInterval(2 * 86_400))
    #expect(try files.contentsOfDirectory(atPath: inbox.path(percentEncoded: false)).isEmpty)
  }

  @Test("should wait for no file once the import was cancelled")
  func shouldStopWaiting() async {
    let held = ImportFiles([FileManager.default.temporaryDirectory.appending(path: "import-absent.md", directoryHint: .notDirectory)])
    let work = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      try await held.bringHere()
    }
    await #expect(throws: CancellationError.self) { try await work.value }
  }
}
