import Foundation
import Testing

@Suite("Log privacy", TestTimeLimit.quick)
struct LogPrivacyTests {
  private static let repository = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../..").standardizedFileURL

  private static let skipped: Set<String> = [".build", ".derived", "Derived", ".git"]

  private static var publicIdentifier: Regex<Substring> { #/\\\([^()]*(?:uuidString|lowercasedString|\.id|\.id\.description|[a-z]ID|[a-z]Id)\s*,\s*privacy:\s*\.public\s*\)/# }

  @Test("should log no record, call, attempt, blob or key id as public text")
  func shouldLogNoIdentifierAsPublicText() throws {
    var offenders: [String] = []
    for root in ["Packages", "Apps"] {
      let enumerator = FileManager.default.enumerator(at: Self.repository.appending(path: root), includingPropertiesForKeys: nil)
      while let url = enumerator?.nextObject() as? URL {
        if Self.skipped.contains(url.lastPathComponent) {
          enumerator?.skipDescendants()
          continue
        }
        guard url.pathExtension == "swift", url.path().contains("/Sources/") else { continue }
        let text = try String(contentsOf: url, encoding: .utf8)
        for (number, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
        where line.contains("privacy: .public") && line.contains(Self.publicIdentifier) {
          offenders.append("\(url.lastPathComponent):\(number + 1)")
        }
      }
    }
    #expect(offenders.isEmpty, "ids logged .public: \(offenders)")
  }

  @Test("should find an identifier logged as public text")
  func shouldFindAnIdentifierLoggedAsPublicText() {
    #expect("call=\\(call.id.uuidString, privacy: .public)".contains(Self.publicIdentifier))
    #expect("blob=\\(row.id.description, privacy: .public)".contains(Self.publicIdentifier))
    #expect("key=\\(keyID, privacy: .public)".contains(Self.publicIdentifier))
    #expect(!"call=\\(call.id.uuidString, privacy: .private(mask: .hash))".contains(Self.publicIdentifier))
    #expect(!"code=\\(error.code, privacy: .public)".contains(Self.publicIdentifier))
  }
}
