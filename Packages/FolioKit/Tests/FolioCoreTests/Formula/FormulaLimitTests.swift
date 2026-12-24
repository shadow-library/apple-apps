import Foundation
import ShadowCore
import ShadowTestSupport
import Synchronization
import Testing

@testable import FolioCore

@Suite("Formula limits", TestTimeLimit.standard)
struct FormulaLimitTests {
  private let sample = FormulaSample.shared

  private func words(_ formula: String) -> String { sample.words(formula) }

  private static let nests: [(open: String, inner: String, close: String)] = [
    ("(", "1", ")"), ("[", "1", "]"), ("-", "1", ""), ("not ", "true", ""), ("abs(", "1", ")"), ("2 ^ ", "1", ""), ("true ? ", "1", " : 2"), ("if(true, ", "1", ")"),
    ("ifs(false, 1, ", "1", ")"),
    ("let(x, 1, ", "x", ")"), ("let(x, ", "1", ", x)"), ("[1].map(", "current", ")"), ("ifError(1 / 0, ", "1", ")"), ("1 + (2 * (", "3", "))"), ("", "[1]", ".reverse()"),
    ("true or false and 1 < 2 + 3 * (", "1", ")"), ("[1].map(true and 1 < 2 + 3 * (", "current", ") ? 1 : 2)"), ("1 + 2 * ifs(false, 1, true and 1 < 2 ? ", "3", " : 4)"),
  ]

  /// A worker thread's stack on every Apple system, the smallest a formula is worked out on.
  private static func onSmallStack<Value: Sendable>(_ work: @escaping @Sendable () -> Value) throws -> Value {
    let result = Mutex<Value?>(nil)
    let done = DispatchSemaphore(value: 0)
    let thread = Thread {
      let value = work()
      result.withLock { $0 = value }
      done.signal()
    }
    thread.stackSize = 512 * 1024
    thread.start()
    done.wait()
    return try #require(result.withLock { $0 })
  }

  @Test func shouldReadAndWorkOutTheDeepestFormulaOnASmallStack() throws {
    let sample = sample
    for nest in Self.nests {
      func formula(_ depth: Int) -> String { String(repeating: nest.open, count: depth) + nest.inner + String(repeating: nest.close, count: depth) }
      func issue(_ depth: Int) -> FormulaFault? {
        do {
          _ = try Formula.parse(formula(depth))
          return nil
        } catch {
          return error.issue.fault
        }
      }
      let deepest = try #require((1...FormulaLimits.depth).last { issue($0) == nil }, "\(nest.open)")
      #expect(deepest >= FormulaLimits.depth / 8, "\(nest.open) \(deepest)")
      #expect(issue(deepest + 1) == .tooDeep && issue(150) == .tooDeep, "\(nest.open)")
      let source = formula(deepest)
      let value = try Self.onSmallStack {
        _ = FormulaChecker(sample.text).check(source)
        return FormulaEngine.compile(source).value(for: sample.row)
      }
      if case .error(let code) = value { #expect(FormulaFault(rawValue: code)?.isBlocking == false, "\(source)") }
    }
  }

  @Test func shouldTakeLongFormulasThatAreNotDeep() {
    #expect(words(Array(repeating: "1", count: 2_000).joined(separator: "+")) == "2000")
    #expect(words(Array(repeating: "true", count: 1_000).joined(separator: " and ")) == "true")
    #expect(words(String(repeating: "false ? 1 : ", count: 700) + "2") == "2")
    #expect(words("lets(" + (0..<500).map { "x, \($0)" }.joined(separator: ", ") + ", x)") == "499")
    #expect(words(String(repeating: " ", count: FormulaLimits.length)) == "")
    #expect(words(String(repeating: " ", count: FormulaLimits.length) + "1") == "!too_long")
  }

  @Test func shouldRefuseAStoredFormThatIsTooLong() throws {
    let typed = Array(repeating: "Price", count: 1_500).joined(separator: "+")
    let error = try #require(throws: FormulaSyntaxError.self) { try sample.text.stored(typed) }
    #expect(error.issue.fault == .tooLong)
    let check = FormulaChecker(sample.text).check(typed)
    #expect(check.stored == nil && check.issues.map(\.fault) == [.tooLong])
  }

  @Test(arguments: [
    ("repeat(repeat(\"ab\", 50000), 2)", "!too_large"), ("repeat(\"a\", 100000).length()", "100000"), ("let(x, repeat(\"a\", 90000), x + x)", "!too_large"),
    ("replaceAll(repeat(\"a\", 1000), \"a\", repeat(\"b\", 1000))", "!too_large"), ("let(x, repeat(\"a \", 9000).split(\" \"), x.map(x))", "!too_large"),
    ("let(x, repeat(\"a\", 100000), [x, x, x, x, x, x, x, x, x, x, x])", "!too_large"), ("repeat(\"a,\", 20001).split(\",\")", "!too_large"),
    ("let(x, repeat(\"a,\", 9999).split(\",\"), concat(x, x, x))", "!too_large"), ("repeat(\"a,\", 9999).split(\",\").map(repeat(\"b\", 90000)).length()", "!too_many_steps"),
    ("[[[[[[[[1]]]]]]]].length()", "1"), ("[[[[[[[[[1]]]]]]]]].length()", "!too_large"), ("lets(a, [1], a, [[a]], a, [[a]], a, [[a]], a, [[a]], a)", "!too_large"),
    ("let(x, repeat(\"a,\", 999).split(\",\"), x.map(x.map(x.map(1).length()).length()).length())", "!too_many_steps"),
    ("let(x, repeat(\"a,\", 9999).split(\",\"), x.map(x.sort().length()))", "!too_many_steps"),
    ("let(x, repeat(\"a\", 50000), test(x + \"b\", \"*\" + x + \"c\"))", "!too_many_steps"), ("let(x, repeat(\"a\", 50000), contains(x + \"b\", x + \"c\"))", "false"),
    ("upper(repeat(\"\u{DF}\", 50000)).length()", "100000"), ("match(repeat(\"a\", 30000), repeat(\"?\", 30000)).length()", "!too_large"), ("ifError(repeat(\"a\", 1e9), 1)", "1"),
    ("formatDate(today(), repeat(\"MMMM\", 25000))", "!too_many_steps"), ("repeat(\"\u{1F469}\u{200D}\u{1F467}\", 4000).split(\"\").unique().length()", "1"),
    ("let(x, repeat(\"a,\", 9999).split(\",\"), x.map(x == x))", "!too_many_steps"),
    ("let(x, repeat(\"a,\", 9999).split(\",\"), x.map(x.includes(\"b\")))", "!too_many_steps"),
    ("let(x, repeat(\"a,\", 9999).split(\",\"), let(t, repeat(\"9\", 100000), x.map(t < t)))", "!too_many_steps"),
    ("let(x, repeat(\"a,\", 9999).split(\",\"), let(t, repeat(\"9\", 100000), x.sort(t).length()))", "!too_many_steps"),
    ("let(x, repeat(\"a,\", 9999).split(\",\"), let(t, repeat(\"9\", 100000), x.map(ifError(t.parseDate(), 1))))", "!too_many_steps"),
    ("let(x, repeat(\"a,\", 9999).split(\",\"), x.map(1.1 ^ 365).length())", "!too_many_steps"),
    ("let(x, repeat(\"a,\", 9999).split(\",\"), x.map(x.at(index)).length())", "10000"),
    ("let(t, repeat(\"9\", 20000), formatDate(today(), repeat(\"MMMM \", 1000), [t, t, t, t, t, t, t, t, t, t, t, t]))", "!too_large"),
  ])
  func shouldStopBeforeItGrowsOrRunsTooLong(_ formula: String, _ expected: String) { #expect(words(formula) == expected, "\(formula)") }

  @Test func shouldBoundWhatItReads() {
    func value(_ formula: String, _ read: ComputedValue) -> ComputedValue {
      FormulaEngine.compile(formula).value(for: FormulaRow(today: FormulaSample.today, minute: 0, value: { _ in read }))
    }
    let long = String(repeating: "a", count: 1_000_000)
    #expect(value("prop(\"title\")", .text(long)) == .text(long))
    #expect(value("empty(prop(\"title\"))", .text(long)) == .flag(false))
    #expect(value("prop(\"title\") + 1", .text(long)) == .error("folio.formula.too_large"))
    #expect(value("length(prop(\"title\"))", .list(Array(repeating: .number(1), count: 20_000))) == .number(20_000))
    #expect(value("length(prop(\"title\"))", .list(Array(repeating: .number(1), count: 20_001))) == .error("folio.formula.too_large"))
    #expect(value("prop(\"title\") * 2", .number(.greatestFiniteMagnitude)) == .error("folio.formula.number_too_large"))
    #expect(value("prop(\"title\") * 2", .number(.nan)) == .error("folio.formula.number_too_large"))
    #expect(value("prop(\"title\") * 1e30", .number(.leastNonzeroMagnitude)) == .number(0))
    for number in [Decimal.leastNonzeroMagnitude, .greatestFiniteMagnitude, -.greatestFiniteMagnitude, .nan, .pi] {
      guard case .text(let text) = value("prop(\"title\") + \"\"", .number(number)) else {
        Issue.record("\(number)")
        continue
      }
      #expect(!text.isEmpty)
    }
  }

  @Test func shouldNeverTrapOnAnyNumbers() throws {
    try forAll(iterations: 1_000) { generator in
      func number() -> String {
        let digits = (0..<generator.int(in: 1...38)).map { _ in String(generator.int(in: 0...9)) }.joined()
        return "\(digits)e\(generator.int(in: -80...3))"
      }
      let (first, second) = (number(), number())
      for formula in [
        "\(first) + \(second)", "\(first) - \(second)", "\(first) * \(second)", "\(first) / \(second)", "\(first) % \(second)", "\(first) ^ \(second)",
        "\(first) ^ -\(generator.int(in: 0...200))",
        "sqrt(\(first))", "round(\(first), \(generator.int(in: -36...36)))", "format(\(first))", "mean(\(first), \(second))",
      ] {
        if case .number(let result) = FormulaEngine.compile(formula).value(for: sample.row) { #expect(FormulaNumber.isInRange(result), "\(formula)") }
      }
    }
  }

  @Test func shouldDivideAndRootLikeDoubles() throws {
    try forAll { generator in
      let (first, second) = (generator.int(in: 1...1_000_000_000), generator.int(in: 1...1_000_000))
      func double(_ formula: String) throws -> Double {
        guard case .number(let number) = FormulaEngine.compile(formula).value(for: sample.row) else { throw CocoaError(.coderInvalidValue) }
        return NSDecimalNumber(decimal: number).doubleValue
      }
      let pairs = [
        (try double("\(first) / \(second)"), Double(first) / Double(second)), (try double("sqrt(\(first) / \(second))"), (Double(first) / Double(second)).squareRoot()),
        (try double("\(first) % \(second)"), Double(first % second)), (try double("\(second) ^ 0.3"), pow(Double(second), 0.3)),
        (try double("1.0\(second) ^ -7"), pow(Double("1.0\(second)") ?? 0, -7)),
      ]
      for (mine, other) in pairs { #expect(abs(mine - other) <= 1e-12 * max(abs(other), 1), "\(first) \(second)") }
      let isExact = FormulaEngine.compile("sqrt(\(first) * \(first)) == \(first) and \(first) * \(second) / \(second) == \(first)").value(for: sample.row)
      #expect(isExact == .flag(true))
    }
  }
}

@Suite("Formula fuzz", TestTimeLimit.property)
struct FormulaFuzzTests {
  private static let pieces = [
    "prop(\"Price\")", "prop(\"Note\")", "prop(\"Colors\")", "prop(\"Trip\")", "prop(\"Prices\")", "prop(\"Broken\")", "prop(\"Related\")", "prop(\"", "\")", "(", ")", "(", ")",
    "[", "]", ",", ",", ".", "?", ":", "+", "-",
    "*", "/", "%", "^", "==", "!=", "<", ">=", "and", "or", "not", "!", "\"", "\\", "1", "0", "2.5", "1e30", "\"a\"", "\"\u{1F469}\u{200D}\u{1F467}\"", "true", "empty", "current",
    "index", "x", "let(x,", "lets(", "/*", "*/", " ",
    "\u{E9}", "\u{0301}", "\u{1F600}", "\u{0}", "=", "&",
  ]

  @Test func shouldSurviveAnyTokens() throws {
    let sample = FormulaSample.shared
    let functions = FormulaFunction.allCases.map(\.rawValue)
    let checker = FormulaChecker(sample.text)
    try forAll(iterations: 4_000) { generator in
      let source = (0..<generator.int(in: 0...25)).map { _ in
        generator.chance(0.2) ? generator.pick(from: functions) + "(" : generator.chance(0.05) ? generator.unicodeString(maxLength: 4) : generator.pick(from: Self.pieces)
      }.joined()
      let check = checker.check(source)
      #expect(check.issues.allSatisfy { $0.range.upperBound <= source.utf16.count })
      let value = FormulaEngine.compile(check.stored ?? source).value(for: sample.row)
      #expect(value == FormulaEngine.compile(check.stored ?? source).value(for: sample.row))
      if let stored = check.stored {
        let back = checker.check(sample.text.displayed(stored))
        #expect(back.stored == stored, "\(source)")
      }
    }
  }

  /// Formulas that can be read, so that the functions meet every kind of value.
  @Test func shouldSurviveAnyFormula() throws {
    let sample = FormulaSample.shared
    let checker = FormulaChecker(sample.text)
    let functions = FormulaFunction.allCases.filter(\.isMethod)
    let leaves = [
      "prop(\"Price\")", "prop(\"Nothing\")", "prop(\"Note\")", "prop(\"Done\")", "prop(\"Due date\")", "prop(\"Trip\")", "prop(\"Status\")", "prop(\"Colors\")",
      "prop(\"Related\")", "prop(\"Prices\")", "prop(\"Tags\")",
      "-3", "0", "1.5", "7", "1e39", "\"\"", "\"a*b\"", "\"days\"", "\"2026-01-31\"", "true", "false", "empty", "[]", "[3, 1, 2]", "[\"b\", \"a\"]", "today()", "now()",
    ]
    try forAll(iterations: 6_000) { generator in
      func formula(_ depth: Int, isItem: Bool) -> String {
        if depth == 0 || generator.chance(0.25) { return isItem && generator.chance(0.5) ? generator.pick(from: ["current", "index"]) : generator.pick(from: leaves) }
        if generator.chance(0.35) {
          let operation = generator.pick(from: ["+", "-", "*", "/", "%", "^", "==", "!=", "<", ">=", "and", "or"])
          return "(\(formula(depth - 1, isItem: isItem)) \(operation) \(formula(depth - 1, isItem: isItem)))"
        }
        let function = generator.pick(from: functions)
        let count = generator.int(in: function.signature.parameters.count { !$0.isOptional }...function.signature.parameters.count)
        let arguments = (0..<count).map { formula(depth - 1, isItem: isItem || (function.visitsItems && $0 > 0)) }
        return "\(function.rawValue)(\(arguments.joined(separator: ", ")))"
      }
      let source = formula(4, isItem: false)
      let check = checker.check(source)
      guard let stored = check.stored else {
        Issue.record("\(source) \(check.issues)")
        return
      }
      let value = FormulaEngine.compile(stored).value(for: sample.row)
      switch value {
      case .error(let code): #expect(FormulaFault(rawValue: code) != nil, "\(source) \(code)")
      case .empty: break
      case .number: #expect(check.type == .number || check.type == .unknown, "\(source)")
      case .text: #expect(check.type == .text || check.type == .unknown, "\(source)")
      case .flag: #expect(check.type == .flag || check.type == .unknown, "\(source)")
      case .date: #expect(check.type == .date || check.type == .unknown, "\(source)")
      case .list, .pages, .tags, .files: #expect(check.type == .list || check.type == .unknown, "\(source)")
      case .options: Issue.record("\(source) gives options")
      }
    }
  }
}
