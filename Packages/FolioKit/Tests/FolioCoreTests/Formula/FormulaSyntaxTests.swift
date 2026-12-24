import Foundation
import ShadowCore
import Testing

@testable import FolioCore

@Suite("Formula syntax", TestTimeLimit.quick)
struct FormulaSyntaxTests {
  private let sample = FormulaSample.shared

  @Test(arguments: [
    ("1 +", FormulaFault.unexpectedEnd, 3..<3, ""), ("1 + * 2", .unexpectedToken, 4..<5, "*"), ("(1", .unexpectedEnd, 2..<2, ""), ("1)", .unexpectedToken, 1..<2, ")"),
    ("1 2", .unexpectedToken, 2..<3, "2"),
    ("[1, 2", .unexpectedEnd, 5..<5, ""), ("[1,]", .unexpectedToken, 3..<4, "]"), ("\"ab", .openText, 0..<3, "\"ab"), ("1 /* a", .openComment, 2..<6, "/* a"),
    ("\"a\\q\"", .unknownEscape, 2..<4, "\\q"),
    ("1 = 2", .unexpectedCharacter, 2..<3, "="), ("a & b", .unexpectedCharacter, 2..<3, "&"), ("\u{1F600} + #", .unexpectedCharacter, 0..<2, "\u{1F600}"),
    ("1 < 2 < 3", .chainedComparison, 6..<7, "<"),
    ("1 == 2 != 3", .chainedComparison, 7..<9, "!="), ("true ? 1", .unexpectedEnd, 8..<8, ""), ("true ? 1 2", .unexpectedToken, 9..<10, "2"),
    ("let(1, 2, 3)", .expectsName, 4..<5, "1"),
    ("let(true, 2, 3)", .expectsName, 4..<8, "true"), ("let(x)", .expectsName, 4..<5, "x"), ("let(x, 1)", .unexpectedToken, 8..<9, ")"),
    ("prop(1)", .expectsPropertyName, 5..<6, "1"), ("prop()", .expectsPropertyName, 5..<6, ")"),
    ("prop(\"Price\", 1)", .unexpectedToken, 12..<13, ","), ("\"a\".length", .unexpectedEnd, 10..<10, ""), ("\"a\".5", .unexpectedToken, 4..<5, "5"),
    ("1..2", .unexpectedToken, 2..<4, ".2"),
    ("123456789012345678901234567890123456789", .invalidNumber, 0..<39, "123456789012345678901234567890123456789"), ("1e400", .invalidNumber, 0..<5, "1e400"),
    ("1e999999", .invalidNumber, 0..<8, "1e999999"),
    ("+1", .unexpectedToken, 0..<1, "+"), (", 1", .unexpectedToken, 0..<1, ","), ("not", .unexpectedEnd, 3..<3, ""),
  ])
  func shouldSayWhereAFormulaCannotBeRead(_ source: String, _ fault: FormulaFault, _ range: Range<Int>, _ token: String) throws {
    let error = try #require(throws: FormulaSyntaxError.self) { try Formula.parse(source) }
    #expect(error.code == fault.rawValue, "\(source)")
    #expect(error.range == range, "\(source)")
    #expect(error.token == token, "\(source)")
    #expect(FormulaEngine.compile(source).value(for: sample.row) == .error(fault.rawValue))
  }

  @Test(arguments: [
    ("nope(1) + 1", FormulaFault.unknownFunction, 0..<4), ("1 + [1].nope()", .unknownFunction, 8..<12), ("\"a\".prop()", .unknownFunction, 4..<8),
    ("\"a\".let(1)", .unknownFunction, 4..<7),
    ("today(1)", .wrongArgumentCount, 0..<5), ("5.today()", .wrongArgumentCount, 2..<7), ("lower()", .wrongArgumentCount, 0..<5), ("if(true)", .wrongArgumentCount, 0..<2),
    ("\"a\".lower(1)", .wrongArgumentCount, 4..<9),
    ("let(x, 1, 2, 3)", .wrongArgumentCount, 0..<3), ("ifs(true)", .wrongArgumentCount, 0..<3), ("current", .unknownName, 0..<7), ("[1].map(1) == [index]", .unknownName, 15..<20),
    ("let(x, x, 1)", .unknownName, 7..<8),
    ("let(x, 1, 2) + x", .unknownName, 15..<16), ("[current].map(1)", .unknownName, 1..<8),
  ])
  func shouldRefuseWhatNoRowCanUse(_ source: String, _ fault: FormulaFault, _ range: Range<Int>) throws {
    let formula = try Formula.parse(source)
    #expect(formula.issues.map(\.fault) == [fault], "\(source)")
    #expect(formula.issues.first?.range == range, "\(source)")
    #expect(formula.value(for: sample.row) == .error(fault.rawValue))
    #expect(try Formula.parse("if(true, 1, \(source))").value(for: sample.row) == .error(fault.rawValue))
  }

  @Test func shouldFindEveryReferenceEvenWhereNoRowReaches() throws {
    let formula = try Formula.parse("if(true, prop(\"title\"), PROP( /* a */ \"\(FormulaSample.id(1).uuidString)\" )) + [prop(\"tags\"), prop(\"created\"), prop(\"edited\")]")
    #expect(formula.references == [.title, .tags, .created, .edited, FormulaSample.key(1)])
    #expect(formula.value(for: sample.row) == .text("Planhome, 2026-03-01 08:00, 2026-03-09 09:15"))
  }

  @Test func shouldGiveAnErrorForAPropertyThatIsGone() throws {
    let gone = "prop(\"\(FormulaSample.id(99).uuidString.lowercased())\")"
    #expect(FormulaEngine.compile(gone).value(for: sample.row) == .error("folio.value.absent_property"))
    #expect(FormulaEngine.compile("if(true, 1, \(gone))").value(for: sample.row) == .number(1))
    #expect(FormulaEngine.compile("prop(\"Some name\")").value(for: sample.row) == .error("folio.value.absent_property"))
    #expect(FormulaEngine.compile("prop(\"Some name\")").references.isEmpty)
  }

  @Test func shouldServeAsTheDatabasesCompiler() {
    let compiler: FormulaCompiler = FormulaEngine.compile
    #expect(compiler("prop(\"title\") + 1").value(for: sample.row) == .text("Plan1"))
    #expect(compiler("prop(\"title\") + 1").references == [.title])
    #expect(compiler("").value(for: sample.row) == .empty)
  }

  @Test func shouldCodeEveryFaultOnce() {
    #expect(FormulaFault.allCases.allSatisfy { $0.rawValue.hasPrefix("folio.formula.") || $0.rawValue.hasPrefix("folio.value.") })
    #expect(FormulaFunction.allCases.allSatisfy { FormulaFunction(calling: $0.rawValue.uppercased()) == $0 })
  }
}
