import Foundation
import Testing

@testable import Folio

@Suite("Temporary folders of a transfer", TestTimeLimit.quick)
@MainActor
struct TransferFolderTests {
  private func isThere(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }

  @Test("should go with its last holder")
  func shouldGoWithItsLastHolder() async throws {
    var folder: TransferFolder? = try TransferFolder()
    let url = try #require(folder?.url)
    #expect(isThere(url))
    folder = nil
    try await LibraryBench.until { !isThere(url) }
  }

  @Test("should clear what a killed run left, and nothing else")
  func shouldClearLeftovers() async throws {
    let temporary = try TransferFolder()
    let left = try TransferFolder(in: temporary.url)
    let archive = temporary.url.appending(path: "folio-archive-1", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: archive, withIntermediateDirectories: true)
    let other = temporary.file("other")
    try Data().write(to: other)
    TransferFolder.clearLeftovers(in: temporary.url)
    #expect(!isThere(left.url) && !isThere(archive) && isThere(other))
  }
}
