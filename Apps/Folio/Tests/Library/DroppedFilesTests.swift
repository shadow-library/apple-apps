import FolioCore
import Foundation
import Testing
import UniformTypeIdentifiers

@testable import Folio

@Suite("Dropped files", TestTimeLimit.quick)
struct DroppedFilesTests {
  private nonisolated final class DraggedBlock: NSItemProvider {
    override var registeredTypeIdentifiers: [String] { [BlockClipboard.format, "public.html"] }
  }

  private nonisolated final class DraggedRow: NSItemProvider {
    override var registeredTypeIdentifiers: [String] { ["public.utf8-plain-text", UTType.folioRows.identifier] }
  }

  @Test func shouldAskForEveryFileBeforeTheDropIsAnswered() async throws {
    var answers = [@Sendable (URL?) -> Void]()
    let dropped = try #require(DroppedFiles([NSItemProvider(), NSItemProvider()]) { _, answer in answers.append(answer) })
    try #require(answers.count == 2, "a provider is good only until the drop is answered")
    let (first, second) = (URL(filePath: "/tmp/One.md"), URL(filePath: "/tmp/Two.md"))
    answers[1](second)
    answers[0](first)
    #expect(await dropped.urls() == [first, second])
  }

  @Test func shouldNameAFileThatWasNotHandedOver() async throws {
    let named = NSItemProvider()
    named.suggestedName = "Trip 1/2.md"
    let dropped = try #require(DroppedFiles([named, NSItemProvider()]) { _, answer in answer(nil) })
    let urls = await dropped.urls()
    #expect(urls.map(\.lastPathComponent) == ["Trip 1-2.md", "Unnamed file"])
    #expect(urls.allSatisfy { !FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) })
  }

  @Test func shouldLeaveBlocksAndPagesOfTheAppAlone() {
    #expect(DroppedFiles([DraggedBlock()]) { _, _ in Issue.record("It is no file.") } == nil)
    #expect(DroppedFiles([]) == nil)
  }

  @Test("should leave rows of a database alone, although they offer their titles as text")
  func shouldLeaveRowsAlone() {
    #expect(DroppedFiles([DraggedRow()]) { _, _ in Issue.record("It is no file.") } == nil)
  }

  @Test("should count the files of a drop and nothing else")
  func shouldCountFiles() {
    #expect(DroppedFiles([NSItemProvider(), DraggedRow(), NSItemProvider()]) { _, answer in answer(nil) }?.count == 2)
  }
}
