import Foundation
import Testing

@testable import Folio

@Suite("ImportFiles", TestTimeLimit.quick)
struct ImportFilesTests {
  @Test("should delete the copy of a dropped file with its folder once nobody needs it, and never the owner's own file")
  func shouldDeleteCopies() throws {
    let files = FileManager.default
    let own = files.temporaryDirectory.appending(path: "folio-import-own-\(UUID().uuidString).md", directoryHint: .notDirectory)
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
}
