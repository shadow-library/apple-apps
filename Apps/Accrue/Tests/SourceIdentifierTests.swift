import Foundation
import ShadowAppShell
import ShadowCore
import Testing

@testable import Accrue

@Suite("Shadow Accrue identifier sources", TestTimeLimit.quick)
struct SourceIdentifierTests {
  @Test("should not leave a string-literal accessibility identifier in the sources")
  func shouldNotLeaveALiteralIdentifier() throws {
    let sources = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../Sources").standardizedFileURL
    let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
    var literals: [String] = []
    for case let url as URL in files where url.pathExtension == "swift" {
      let source = try String(contentsOf: url, encoding: .utf8).replacing(#/\b(?:Locale|TimeZone|Calendar)\(identifier:\s*"[^"]*"/#, with: "")
      if source.contains(#/[iI]dentifier:\s*"|accessibilityIdentifier\(\s*"/#) { literals.append(url.lastPathComponent) }
    }
    #expect(literals.isEmpty, "\(literals)")
  }

  @Test("should keep every allowed-sharing row identifier distinct")
  func shouldKeepConsentRowIdentifiersDistinct() {
    let consents = ["api.anthropic.com", "openrouter.ai"].flatMap { host in ConsentDisclosure.accrue.map { "\(host)|\($0.dataClass)" } }
    #expect(Set(consents.map(ShellAccessibilityID.aiConsentRevoke.row)).count == consents.count)
  }
}
