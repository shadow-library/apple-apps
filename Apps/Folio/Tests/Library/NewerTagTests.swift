import FolioCore
import Foundation
import ShadowCore
import Testing

@testable import Folio

@MainActor
@Suite("Tags of a newer version", TestTimeLimit.quick)
struct NewerTagTests {
  @Test func shouldKeepAColorItDoesNotKnowThroughARename() async throws {
    let bench = try await LibraryBench()
    let writes = TagWrites(bench.workspace)
    let tag = try await writes.create("Work")
    let future = Future(bench.workspace)
    try await future.write(["color": "ultraviolet"], to: tag.ref)
    let shown = try #require(try await bench.tag("Work"))
    #expect(shown.hasUnknownColor && shown.color == .gray)
    try await writes.rename(tag, to: "Job")
    #expect(try await future.field("color", of: tag.ref) == "ultraviolet")
    try await writes.setColor(.gray, of: tag)
    #expect(try await future.field("color", of: tag.ref) == "gray", "gray can be chosen, though it is what was shown")
  }
}
