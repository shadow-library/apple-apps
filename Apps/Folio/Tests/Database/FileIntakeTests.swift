import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Files dropped on a cell", TestTimeLimit.standard)
@MainActor
struct FileIntakeTests {
  private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }

  /// A copy as a drop makes it, in a folder of its own.
  private func copy(named name: String) throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "Dropped/\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appending(path: name, directoryHint: .notDirectory)
    try Data("Text".utf8).write(to: url)
    return url
  }

  /// A drop that hands over the files, and nothing where there is none.
  private func dropped(_ files: [URL?]) throws -> DroppedFiles {
    var left = files
    return try #require(DroppedFiles(files.map { _ in NSItemProvider() }) { _, answer in answer(left.removeFirst()) })
  }

  @Test("should take dropped files in their order and by their names")
  func shouldTakeDroppedFiles() async throws {
    let bench = try TransferBench()
    let files = [try copy(named: "One.txt"), try copy(named: "Two.txt")]
    let added = try await FileIntake.add(try dropped(files), to: try bench.workspace("Notes"))
    #expect(added.map(\.name) == ["One.txt", "Two.txt"])
  }

  @Test("should delete the copy of a dropped file once it is in the workspace")
  func shouldDeleteCopies() async throws {
    let bench = try TransferBench()
    let file = try copy(named: "One.txt")
    _ = try await FileIntake.add(try dropped([file]), to: try bench.workspace("Notes"))
    #expect(!exists(file.deletingLastPathComponent()))
  }

  /// The panel of a cell says of this error, and of no other, that the files could not be read.
  @Test("should refuse a file that was not handed over")
  func shouldRefuseAFileThatIsNotThere() async throws {
    let bench = try TransferBench()
    let (files, workspace) = (try dropped([nil]), try bench.workspace("Notes"))
    await #expect(throws: CocoaError.self) { try await FileIntake.add(files, to: workspace) }
  }

  @Test("should delete the copies also when one of the files was not handed over")
  func shouldDeleteCopiesAfterAFailure() async throws {
    let bench = try TransferBench()
    let file = try copy(named: "One.txt")
    let (files, workspace) = (try dropped([file, nil]), try bench.workspace("Notes"))
    _ = try? await FileIntake.add(files, to: workspace)
    #expect(!exists(file.deletingLastPathComponent()))
  }
}
