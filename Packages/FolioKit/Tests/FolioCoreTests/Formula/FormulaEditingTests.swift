import Foundation
import ShadowCore
import Testing

@testable import FolioCore

@Suite("Formula editing", TestTimeLimit.quick)
struct FormulaEditingTests {
  private func property(_ number: Int, _ name: String, _ type: PropertyType, formula: String = "") -> PropertyRecord {
    var config = PropertyConfig()
    config.formula = formula
    return PropertyRecord(id: PropertyID(FormulaSample.id(number)), database: PageID(FormulaSample.id(0)), name: name, type: type, config: config, rank: .first)
  }

  /// The whole way an editor takes, as the screens follow it.
  @Test func shouldEditAFormulaFromOpeningToSaving() throws {
    let total = property(3, "Total", .formula)
    let text = FormulaText([property(1, "Price", .number), property(2, "Amount", .number), total].map { FormulaField($0) } + [FormulaField(.title, named: "Name")])
    let checker = FormulaChecker(text, for: total.id)
    var typed = text.displayed(total.config.formula)
    #expect(typed == "" && checker.check(typed).stored == "")

    // The owner types two letters, takes the first suggestion, and goes on.
    typed = "amount * pr"
    let completion = FormulaCompletion(typed, caret: typed.utf16.count, text: text)
    let item = try #require(completion.items.first { $0.subject != .property(.property(total.id)) })
    #expect(item.subject == .property(FormulaSample.key(1)))
    typed = FormulaSource.replacing([(completion.range, item.insertion)], in: typed)
    #expect(typed == "amount * prop(\"Price\")")
    #expect(text.references(in: typed).map(\.key) == [FormulaSample.key(1)])

    let check = checker.check(typed)
    #expect(check.issues.isEmpty && check.type == .number)
    let stored = try #require(check.stored)
    let row = FormulaRow(today: FormulaSample.today, minute: 0, value: { $0 == FormulaSample.key(1) ? .number(2.5) : .number(4) })
    #expect(FormulaEngine.compile(stored).value(for: row) == .number(10))

    // Opened again after a rename on another device.
    let renamed = FormulaText([property(1, "Unit price", .number), property(2, "Amount", .number), property(3, "Total", .formula, formula: stored)].map { FormulaField($0) })
    #expect(renamed.displayed(stored) == "prop(\"Amount\") * prop(\"Unit price\")")
    #expect(try renamed.stored(renamed.displayed(stored)) == stored)
    #expect(FormulaChecker(renamed, for: total.id).check("Total + 1").issues.map(\.fault) == [.loop])
  }
}
