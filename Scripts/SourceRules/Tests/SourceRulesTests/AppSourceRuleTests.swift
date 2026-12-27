import Foundation
import ShadowSourceRules
import Testing

@Suite("App source rules")
struct AppSourceRuleTests {
  private static let repository = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../..").standardizedFileURL
  /// Catalog shows raw materials and colours on purpose, and Reader draws its page from the reader's own palette.
  private static let tokenApps = ["Accrue", "Folio", "NovelForge"]
  private static let apps = tokenApps + ["Catalog", "Reader"]

  private static func sources(of apps: [String]) throws -> [RuleSource] {
    try apps.flatMap { try SourceRules.sources(in: repository, under: "Apps/\($0)/Sources") }
  }

  @Test("should draw glass and materials only through the design system")
  func shouldLeaveGlassToTheDesignSystem() throws {
    let sources = try Self.sources(of: Self.tokenApps)
    #expect(SourceRules.offenders(of: SourceRules.glass, in: sources) == [])
    #expect(SourceRules.offenders(of: SourceRules.material, in: sources) == [])
  }

  @Test("should take every colour from a token")
  func shouldUseNoLiteralColour() throws {
    #expect(SourceRules.offenders(of: SourceRules.literalColour, in: try Self.sources(of: Self.tokenApps)) == [])
  }

  @Test("should ask only through the shared alerts")
  func shouldAskThroughSharedAlerts() throws {
    #expect(SourceRules.filesUsingSystemAlerts(in: try Self.sources(of: Self.apps)) == [])
  }

  @Test("should log no identifier as public text", arguments: ["Apps", "Packages"])
  func shouldLogNoIdentifierAsPublicText(root: String) throws {
    let sources = try SourceRules.sources(in: Self.repository, under: root).filter { $0.path.contains("/Sources/") }
    #expect(SourceRules.offenders(of: SourceRules.publicIdentifier, in: sources) == [])
  }
}
