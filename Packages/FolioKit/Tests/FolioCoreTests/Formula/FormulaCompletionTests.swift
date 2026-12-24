import ShadowCore
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("Formula completion", TestTimeLimit.quick)
struct FormulaCompletionTests {
  private let text = FormulaSample.shared.text

  /// Completes at the bar in the text.
  private func complete(_ marked: String) throws -> (completion: FormulaCompletion, typed: String) {
    let bar = try #require(marked.firstIndex(of: "|"))
    let typed = marked.replacing("|", with: "", maxReplacements: 1)
    return (FormulaCompletion(typed, caret: marked[..<bar].utf16.count, text: text), typed)
  }

  /// The text with the best item put in, and a bar where the caret goes.
  private func best(_ marked: String) throws -> String {
    let (completion, typed) = try complete(marked)
    guard let item = completion.items.first else { return "" }
    let insertion = FormulaSource.replacing([(item.caret..<item.caret, "|")], in: item.insertion)
    return FormulaSource.replacing([(completion.range, insertion)], in: typed)
  }

  @Test(arguments: [
    ("leng|", "length(|)"), ("1 + tod|", "1 + today()|"), ("leng|th(1)", "length|(1)"), ("pri|", "prop(\"Price\")|"), ("du|", "prop(\"Due date\")|"),
    ("1 + Due da|", "1 + prop(\"Due date\")|"), ("Due da|te + 1", "prop(\"Due date\")| + 1"),
    ("prop(\"Du|", "prop(\"Due date\")|"), ("prop(\"Du|\")", "prop(\"Due date\")|"), ("1 + prop(\"|\") * 2", "1 + prop(\"Name\")| * 2"), ("prop(\"Pr|ic\"", "prop(\"Price\")|"),
    ("betw|", "dateBetween(|)"), ("tru|", "true|"), ("emp|", "prop(\"Empty text\")|"),
    ("\"a\".up|", "\"a\".upper()|"), ("\"a\".cont|(\"b\")", "\"a\".contains|(\"b\")"), ("[1].fil|", "[1].filter(|)"), ("[1].filter(cur|)", "[1].filter(current|)"),
    ("map([1], ind|", "map([1], index|"), ("let(total, 1, tot|", "let(total, 1, total|"),
    ("lets(aa, 1, bbb, 2, bb|)", "lets(aa, 1, bbb, 2, bbb|)"), ("pro|", "prop(\"Project\")|"), ("prop|", "prop(\"|\")"), ("if(true, date|", "if(true, dateAdd(|)"),
  ])
  func shouldPutInTheBestMatch(_ marked: String, _ expected: String) throws {
    let result = try best(marked)
    #expect(result == expected, "\(marked)")
  }

  @Test(arguments: [
    "\"le|", "\"le|\"", "/* le| */", "1 /* le|", "1|", "(1)|", "# le|", "12 + \"pri|ce\"", "true and|", "prop(\"Price\")|", "xyzzy|", "lower(\"pr|\")", "let(to|", "lets(|",
    "let(to|, 1, 2)",
  ])
  func shouldOfferNothingWhereNothingFits(_ marked: String) throws { #expect(try complete(marked).completion.items.isEmpty, "\(marked)") }

  @Test func shouldOfferEverythingWhereAValueIsMissing() throws {
    for marked in ["|", "1 + |", "lower(|)", "[1, |", "not |"] {
      let completion = try complete(marked).completion
      #expect(completion.range.isEmpty, "\(marked)")
      #expect(completion.items.first?.subject == .property(.title), "\(marked)")
      #expect(completion.items.contains { $0.subject == .function(.length) } && completion.items.contains { $0.subject == .constant }, "\(marked)")
      #expect(Set(completion.items.map(\.id)).count == completion.items.count)
    }
    #expect(try complete("[1].|").completion.items.allSatisfy { if case .function(let function) = $0.subject { function.isMethod } else { false } })
    #expect(try complete("[1].map(|)").completion.items.prefix(2).map(\.label) == ["current", "index"])
  }

  @Test func shouldKnowTheCallAroundTheCaret() throws {
    func call(_ marked: String) throws -> FormulaCompletion.Call? { try complete(marked).completion.call }
    #expect(try call("dateAdd(today(), 1, |)") == FormulaCompletion.Call(function: .dateAdd, argument: 2))
    #expect(try call("today().dateAdd(1, |") == FormulaCompletion.Call(function: .dateAdd, argument: 2))
    #expect(try call("if(true, [1, 2, (3 + |") == FormulaCompletion.Call(function: .if, argument: 1))
    #expect(try call("if(true, lower(\"a\")|") == FormulaCompletion.Call(function: .if, argument: 1))
    #expect(try call("1 + |") == nil)
  }

  @Test func shouldTakeAnyTextAndAnyCaret() throws {
    try forAll { generator in
      let parts = ["prop(\"", "Due ", "date", "\")", "let(", "x", ",", ".", "[", "]", "(", ")", "\"", "/*", "*/", " ", "\u{1F600}", "and", "1", "+"]
      let typed = (0..<generator.int(in: 0...12)).map { _ in generator.pick(from: parts) }.joined()
      let completion = FormulaCompletion(typed, caret: generator.int(in: -2...typed.utf16.count + 2), text: text)
      #expect(completion.range.lowerBound >= 0 && completion.range.upperBound <= typed.utf16.count)
    }
  }
}
