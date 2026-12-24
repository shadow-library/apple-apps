import Foundation
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("HTML round trip", TestTimeLimit.property)
struct HTMLRoundTripTests {
  @Test func shouldReadBackTheBlocksItWrote() throws {
    try forAll(iterations: 1200) { generator in
      var trees = RandomTrees(generator, .html)
      let branches = trees.branches()
      var writing = HTMLWriter.Options()
      writing.links = MarkupWorld.links
      if generator.chance(0.5) { writing.title = "A page" }
      let text = HTMLWriter.document(branches, options: writing)
      let read = try HTMLReader.document(text)
      #expect(read.title == writing.title)
      if let mismatch = OutlineMismatch(branches.settled(.html), read.branches.settled(.html), String(text.drop { $0 != "}" }.split(separator: "<main>").last ?? "")) {
        throw mismatch
      }
    }
  }
}
