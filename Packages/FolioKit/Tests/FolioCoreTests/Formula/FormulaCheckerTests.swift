import Foundation
import ShadowCore
import Testing

@testable import FolioCore

@Suite("Formula checker", TestTimeLimit.quick)
struct FormulaCheckerTests {
  private let sample = FormulaSample.shared

  private func check(_ typed: String) -> FormulaCheck { FormulaChecker(sample.text).check(typed) }

  @Test(arguments: [
    ("1 + 2", FormulaType.number), ("\"a\" + 1", .text), ("prop(\"Nothing\") + \"a\"", .text), ("prop(\"Prices\").first() + 1", .unknown), ("today() > now()", .flag),
    ("[1]", .list), ("prop(\"Status\")", .text),
    ("prop(\"Colors\").filter(true)", .list), ("prop(\"Tags\")", .list), ("prop(\"Due date\")", .date), ("prop(\"Created\")", .date), ("prop(\"Done\")", .flag),
    ("prop(\"Twice\") / 2", .number), ("prop(\"Twice\")", .number),
    ("prop(\"Broken\")", .number), ("if(true, 1, 2)", .number), ("if(true, 1, \"a\")", .unknown), ("if(true, 1)", .number), ("if(true, empty, today())", .date),
    ("true ? \"a\" : \"b\"", .text), ("true ? 1 : \"b\"", .unknown),
    ("ifs(true, 1, false, 2, 3)", .number), ("ifs(true, 1, false, \"a\")", .unknown), ("ifError(1 / 0, 0)", .number), ("let(x, 1, x)", .number),
    ("lets(a, today(), b, a, year(b))", .number), ("[1, 2].first()", .number),
    ("[1, \"a\"].first()", .unknown), ("[[1], [2]].flat().last()", .number), ("[1, 2].map(format(current)).first()", .text), ("[1, 2].map(index).at(0)", .number),
    ("prop(\"Related\").map(name(current)).first()", .text),
    ("min(1, 2)", .number), ("max([today()])", .date), ("min(prop(\"Prices\"))", .unknown), ("concat([1], [2]).first()", .number), ("split(\"a\", \"b\").first()", .text),
    ("empty", .unknown), ("", .unknown), ("-empty", .number),
    ("prop(\"Name\")", .text), ("if(true, prop(\"Status\"), \"None\")", .text), ("if(true, prop(\"Status\"), \"None\").first()", .unknown), ("\"\" + today()", .text),
    ("if(true, \"\", 1)", .number), ("if(true, \"\", 1) + 1", .unknown), ("if(true, \"\", 1) * 2", .number),
    ("max(\"\", 1)", .number), ("let(x, \"\", x + 1)", .text), ("prop(\"Prices\")", .list), ("not empty", .flag), ("2 ^ 2", .number),
    ("prop(\"Colors\").first() == \"Red\"", .flag),
  ])
  func shouldInferTheResult(_ typed: String, _ type: FormulaType) {
    let check = check(typed)
    #expect(check.type == type, "\(typed)")
    #expect(check.issues.isEmpty, "\(typed) \(check.issues)")
    #expect(check.stored != nil, "\(typed)")
  }

  @Test(arguments: [
    ("\"3\" * 2", FormulaFault.expectsNumber, 0..<3), ("1 + true", .expectsNumber, 4..<8), ("prop(\"Note\") - 1", .expectsNumber, 0..<12),
    ("prop(\"Due date\") + 1", .expectsNumber, 0..<16),
    ("1 + 2 - \"a\"", .expectsNumber, 8..<11), ("lower(1)", .expectsText, 6..<7), ("prop(\"Price\").contains(\"1\")", .expectsText, 0..<13), ("if(1, 2, 3)", .expectsFlag, 3..<4),
    ("1 ? 2 : 3", .expectsFlag, 0..<1),
    ("true and \"a\"", .expectsFlag, 9..<12), ("not 1", .expectsFlag, 4..<5), ("year(\"2026\")", .expectsDate, 5..<11), ("first(1)", .expectsList, 6..<7),
    ("name(1)", .expectsPage, 5..<6), ("id(prop(\"Status\"))", .expectsPage, 3..<17),
    ("1 == \"1\"", .notComparable, 0..<8), ("true < false", .notComparable, 0..<12), ("prop(\"Price\") > today()", .notComparable, 0..<23),
    ("dateAdd(today(), 1, \"eons\")", .unknownUnit, 20..<26),
    ("[1, 2].filter(current)", .expectsFlag, 14..<21), ("[1, 2].map(current.lower())", .expectsText, 11..<18), ("let(x, \"a\", x * 2)", .expectsNumber, 12..<13),
    ("sum(1, \"a\")", .expectsNumber, 7..<10),
    ("length(1)", .expectsText, 7..<8), ("ifs(1, 2)", .expectsFlag, 4..<5), ("round(\"a\")", .expectsNumber, 6..<9),
    ("prop(\"deleted:\(FormulaSample.id(99).uuidString.lowercased())\")", .absentProperty, 0..<52),
  ])
  func shouldWarnOfWhatIsSureToFail(_ typed: String, _ fault: FormulaFault, _ range: Range<Int>) {
    let check = check(typed)
    #expect(check.issues.map(\.fault) == [fault], "\(typed)")
    #expect(check.issues.first?.range == range, "\(typed)")
    #expect(check.stored != nil && !fault.isBlocking)
    #expect(sample.value(typed) == .error(fault.rawValue), "\(typed)")
  }

  @Test func shouldReportEveryIssueInOrderAndRefuseToStore() {
    let check = check("nope(1) + prop(\"Nope\") + lower() + what + lower(2)")
    #expect(check.issues.map(\.fault) == [.unknownFunction, .unknownProperty, .wrongArgumentCount, .unknownName, .expectsText])
    #expect(check.issues.map(\.token) == ["nope", "\"Nope\"", "lower", "what", "2"])
    #expect(check.stored == nil)
    #expect(self.check("1 +").issues.map(\.fault) == [.unexpectedEnd])
    #expect(self.check("prop(\"Price\") +").references == [FormulaSample.key(1)])
  }

  @Test func shouldAgreeWithTheEvaluatorOnEveryKindOfArgument() {
    let arguments = ["1", "\"a\"", "true", "today()", "[1]", "[\"a\"]", "prop(\"Status\")", "prop(\"Project\")", "prop(\"Tags\")", "empty"]
    let faults: Set<FormulaFault> = [.expectsNumber, .expectsText, .expectsFlag, .expectsDate, .expectsList, .expectsPage, .notComparable, .unknownUnit]
    let checker = FormulaChecker(sample.text)
    for function in FormulaFunction.allCases where function.isMethod {
      let count = function.signature.parameters.count
      for combination in 0..<[1, 10, 100, 1000, 1000][count] {
        let given = (0..<count).map { place in arguments[combination / [1, 10, 100, 1][place] % arguments.count] }
        let formula = "\(function.rawValue)(\(given.joined(separator: ", ")))"
        let check = checker.check(formula)
        let error: String? = if case .error(let code) = FormulaEngine.compile(check.stored ?? "").value(for: sample.row) { code } else { nil }
        let isWarned = check.issues.contains { faults.contains($0.fault) }
        let isWrong = error.flatMap(FormulaFault.init).map(faults.contains) ?? false
        // An argument that is never reached does no harm, and what a list holds is known only when it is read.
        let isLenient = function.visitsItems || function == .if || function == .ifs || function == .ifError
        if isWarned, !isLenient, error == nil { Issue.record("\(formula) works") }
        let dependsOnValues = function == .sort || function == .min || function == .max || (function.signature.parameters.last?.kind == .unit && formula.contains("prop"))
        if isWrong, !isWarned, !dependsOnValues { Issue.record("\(formula) fails") }
      }
    }
  }

  @Test func shouldFindALoopThroughOtherFormulas() {
    func field(_ number: Int, _ formula: String) -> FormulaField {
      var config = PropertyConfig()
      config.formula = formula
      return FormulaField(
        PropertyRecord(id: PropertyID(FormulaSample.id(number)), database: PageID(FormulaSample.id(0)), name: "F\(number)", type: .formula, config: config, rank: .first))
    }
    func prop(_ number: Int) -> String { "prop(\"\(FormulaSample.id(number).uuidString.lowercased())\")" }
    let text = FormulaText([field(1, "1"), field(2, prop(3)), field(3, "\(prop(1)) + 1"), field(4, prop(4)), field(5, prop(6)), field(6, prop(5))])
    let first = FormulaChecker(text, for: PropertyID(FormulaSample.id(1)))
    let check = first.check("prop(\"F1\") + prop(\"F2\") + prop(\"F4\") + prop(\"F5\")")
    #expect(check.issues.map(\.fault) == [.loop, .loop])
    #expect(check.issues.map(\.token) == ["prop(\"F1\")", "prop(\"F2\")"])
    #expect(check.stored == nil && check.type == .unknown)
    #expect(FormulaChecker(text).check("prop(\"F2\")").issues.isEmpty)
    #expect(FormulaChecker(text).check("prop(\"F2\") + 1").type == .number)
    #expect(FormulaChecker(text, for: PropertyID(FormulaSample.id(2))).check("prop(\"F3\")").issues.isEmpty)
    #expect(FormulaChecker(text, for: PropertyID(FormulaSample.id(3))).check("prop(\"F2\")").issues.map(\.fault) == [.loop])
  }

  @Test func shouldTakeAChainOfFormulasOfAnyLength() {
    let count = 2_000
    let fields = (1...count).map { number in
      var config = PropertyConfig()
      config.formula = number == count ? "1" : "prop(\"\(FormulaSample.id(number + 1).uuidString.lowercased())\") + 1"
      return FormulaField(
        PropertyRecord(id: PropertyID(FormulaSample.id(number)), database: PageID(FormulaSample.id(0)), name: "F\(number)", type: .formula, config: config, rank: .first))
    }
    let checker = FormulaChecker(FormulaText(fields), for: PropertyID(FormulaSample.id(count)))
    #expect(checker.check("prop(\"F1\")").issues.map(\.fault) == [.loop])
    #expect(FormulaChecker(FormulaText(fields)).check("prop(\"F1\")").type == .number)
  }
}
