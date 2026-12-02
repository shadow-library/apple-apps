import ShadowAI
import ShadowCore
import ShadowSyncRuntime
import Testing

@testable import ShadowAppShell

@Suite("Shell accessibility identifiers", TestTimeLimit.quick)
struct ShellAccessibilityIDTests {
  private static func isSegment(_ segment: Substring) -> Bool {
    let words = segment.split(separator: "-", omittingEmptySubsequences: false)
    return words.allSatisfy { !$0.isEmpty && $0.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) } }
  }

  @Test("should give every identifier a distinct value")
  func shouldGiveEveryIdentifierADistinctValue() {
    let values = ShellAccessibilityID.allCases.map(\.id)
    #expect(Set(values).count == values.count)
  }

  @Test("should form every identifier from lowercase kebab segments under the shell prefix")
  func shouldFormEveryIdentifierFromLowercaseKebabSegmentsUnderTheShellPrefix() {
    for id in ShellAccessibilityID.allCases {
      let segments = id.id.split(separator: ".", omittingEmptySubsequences: false)
      #expect(segments.first == "shell", "\(id.id)")
      #expect(segments.count == 3, "\(id.id)")
      #expect(segments.allSatisfy(Self.isSegment), "\(id.id)")
    }
  }

  @Test("should name the demo banner and the provider sheet controls under the shell prefix")
  func shouldNameTheDemoBannerAndTheProviderSheetControlsUnderTheShellPrefix() {
    #expect(ShellAccessibilityID.demoBanner.id == "shell.demo.banner")
    #expect(ShellAccessibilityID.demoDetails.id == "shell.demo.details")
    #expect(ShellAccessibilityID.providerNotNow.id == "shell.provider-sheet.not-now")
    #expect(ShellAccessibilityID.useSavedKey.id == "shell.provider-sheet.use-saved-key")
    #expect(ShellAccessibilityID.tryDemo.id == "shell.provider-sheet.try-demo")
  }

  @Test("should add a row segment holding the normalized key")
  func shouldAddARowSegmentHoldingTheNormalizedKey() {
    #expect(ShellAccessibilityID.aiKeyField.row("openrouter") == "shell.ai-settings.key-field.row.openrouter")
    #expect(ShellAccessibilityID.aiConsentRevoke.row("Host.Example|Journal Text") == "shell.ai-settings.consent-revoke.row.host-example-journal-text")
  }

  @Test("should keep every row id well formed for the keys the shell uses")
  func shouldKeepEveryRowIdWellFormedForTheKeysTheShellUses() {
    let providers = SyncProviderKind.allCases.map(\.rawValue)
    let fields = SyncS3Form.Field.allCases.map(\.rawValue)
    let consent = ["api.anthropic.com|journal_text", "openrouter.ai|Chapter Text"]
    let keys = ModelProviderKind.allCases.map(\.rawValue) + Pace.allCases.map(\.rawValue) + providers + fields + consent + ["1", "24"]
    for base in ShellAccessibilityID.rowBases {
      for key in keys {
        let row = base.row(key)
        let segments = row.split(separator: ".", omittingEmptySubsequences: false)
        #expect(segments.count == 5 && segments[3] == "row", "\(row)")
        #expect(segments.allSatisfy(Self.isSegment), "\(row)")
      }
    }
  }

  @Test("should lowercase camel-case keys and turn separators into hyphens")
  func shouldLowercaseCamelCaseKeysAndTurnSeparatorsIntoHyphens() {
    #expect(ShellAccessibilityID.normalized("iCloud") == "icloud")
    #expect(ShellAccessibilityID.normalized("localFolder") == "localfolder")
    #expect(ShellAccessibilityID.normalized("api.anthropic.com|journal_text") == "api-anthropic-com-journal-text")
  }

  @Test("should give an empty key a segment of its own")
  func shouldGiveAnEmptyKeyASegmentOfItsOwn() {
    #expect(ShellAccessibilityID.syncS3Field.row("") == "shell.sync-s3.field.row.empty")
  }

  @Test("should keep the keys of one domain distinct after normalizing")
  func shouldKeepTheKeysOfOneDomainDistinctAfterNormalizing() {
    let domains = [
      SyncProviderKind.allCases.map(\.rawValue), ModelProviderKind.allCases.map(\.rawValue), Pace.allCases.map(\.rawValue),
      SyncS3Form.Field.allCases.map(\.rawValue), (1...24).map(String.init),
    ]
    for keys in domains { #expect(Set(keys.map(ShellAccessibilityID.normalized)).count == keys.count) }
  }

  @Test("should not be one-to-one for keys that differ only by case or separator")
  func shouldNotBeOneToOneForKeysThatDifferOnlyByCaseOrSeparator() {
    #expect(ShellAccessibilityID.normalized("Ab") == ShellAccessibilityID.normalized("aB"))
    #expect(ShellAccessibilityID.normalized("a.b") == ShellAccessibilityID.normalized("a|b"))
  }

  @Test("should not let a row id collide with a plain identifier")
  func shouldNotLetARowIdCollideWithAPlainIdentifier() {
    let plain = Set(ShellAccessibilityID.allCases.map(\.id))
    #expect(ShellAccessibilityID.rowBases.allSatisfy { !plain.contains($0.row("anthropic")) })
  }
}
