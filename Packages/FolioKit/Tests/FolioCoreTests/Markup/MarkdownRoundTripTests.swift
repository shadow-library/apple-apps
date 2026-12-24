import Foundation
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("Markdown round trip", TestTimeLimit.property)
struct MarkdownRoundTripTests {
  @Test func shouldReadBackTheBlocksItWrote() throws {
    try forAll(iterations: 1200) { generator in
      var trees = RandomTrees(generator, .markdown)
      let branches = trees.branches()
      var writing = MarkdownWriter.Options()
      writing.links = MarkupWorld.links
      let text = MarkdownWriter.text(of: branches, options: writing)
      var reading = MarkdownReader.Options()
      reading.resolver = MarkupWorld.resolver
      let read = try MarkdownReader.read(text, options: reading).branches
      if let mismatch = OutlineMismatch(branches.settled(.markdown), read.settled(.markdown), text) { throw mismatch }
    }
  }
}
