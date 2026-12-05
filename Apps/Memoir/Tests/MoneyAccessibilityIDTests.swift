import Foundation
import Testing

@testable import Memoir

@Suite("MoneyAccessibilityID", TestTimeLimit.quick)
struct MoneyAccessibilityIDTests {
  private static let fixedForm = /^memoir\.(money|receipts)\.[a-z0-9]+(-[a-z0-9]+)*\.[a-z0-9]+(-[a-z0-9]+)*$/
  private static let rowForm = /^memoir\.(money|receipts)\.[a-z0-9]+(-[a-z0-9]+)*(\.[a-z0-9]+(-[a-z0-9]+)*)*\.row\.[a-z0-9][a-z0-9.\-]*$/

  private static let sampleIDs = [UUID(), UUID(uuidString: "8F14E45F-CEEA-467F-A8D5-1C0E0D8B2F10")!]
  private static let sampleKeys = ["groceries", "eating_out", "2026-11-01", "star.circle", "USD"]

  @Test("should give every fixed identifier the memoir.<area>.<screen>.<element> kebab-case form")
  func shouldUseTheKebabCaseForm() {
    for id in MoneyAccessibilityID.fixed {
      #expect(id.wholeMatch(of: Self.fixedForm) != nil, "\(id)")
      #expect(id.hasPrefix("memoir.money."), "\(id)")
    }
    for id in ReceiptsAccessibilityID.fixed {
      #expect(id.wholeMatch(of: Self.fixedForm) != nil, "\(id)")
      #expect(id.hasPrefix("memoir.receipts."), "\(id)")
    }
  }

  @Test("should not repeat a fixed identifier within or across areas")
  func shouldKeepFixedIdentifiersUnique() {
    let all = MoneyAccessibilityID.fixed + ReceiptsAccessibilityID.fixed
    #expect(Set(all).count == all.count)
  }

  private static var sampleRows: [String] {
    sampleIDs.flatMap { MoneyAccessibilityID.rows(id: $0) } + sampleKeys.flatMap { MoneyAccessibilityID.rows(key: $0) }
      + sampleIDs.flatMap { id in sampleKeys.map { MoneyAccessibilityID.gameClose(budget: id, periodStart: $0) } }
      + sampleIDs.flatMap { id in sampleKeys.map { MoneyAccessibilityID.gameUnjudged(budget: id, periodStart: $0) } }
      + sampleKeys.flatMap { key in ["essential", "not-essential"].map { MoneyAccessibilityID.categoryRowEssentialState(key, $0) } }
  }

  @Test("should build lowercase kebab-case row identifiers from the key and never from a position")
  func shouldBuildWellFormedRowIdentifiers() {
    for id in Self.sampleRows {
      #expect(id.wholeMatch(of: Self.rowForm) != nil, "\(id)")
      #expect(id == id.lowercased(), "\(id)")
    }
  }

  @Test("should give each key its own row identifiers and keep them apart from the fixed ones")
  func shouldKeepRowIdentifiersUnique() {
    let rows = Self.sampleRows
    #expect(Set(rows).count == rows.count)
    #expect(Set(rows).isDisjoint(with: Set(MoneyAccessibilityID.fixed + ReceiptsAccessibilityID.fixed)))
  }

  @Test("should keep the escaped forms of the keys the views pass apart")
  func shouldEscapeKeysOneToOne() {
    #expect(MoneyAccessibilityID.categoryRowMenu("a_b") != MoneyAccessibilityID.categoryRowMenu("a-b"))
    #expect(MoneyAccessibilityID.goalFormSymbol("star.circle") != MoneyAccessibilityID.goalFormSymbol("star-circle"))
  }

  @Test("should turn a symbol name into one kebab-case segment")
  func shouldSanitiseSymbolNames() {
    #expect(MoneyAccessibilityID.goalFormSymbol("star.circle") == "memoir.money.goal-form.symbol.row.star-dot-circle")
  }
}
