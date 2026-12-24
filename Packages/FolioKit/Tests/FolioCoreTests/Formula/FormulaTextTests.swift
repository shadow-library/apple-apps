import Foundation
import ShadowCore
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("Formula text", TestTimeLimit.quick)
struct FormulaTextTests {
  private static func text(_ names: [String], title: String = "Name") -> FormulaText {
    let properties = names.enumerated().map { index, name in
      FormulaField(PropertyRecord(id: PropertyID(FormulaSample.id(index + 1)), database: PageID(FormulaSample.id(0)), name: name, type: .number, rank: .first))
    }
    return FormulaText([FormulaField(.title, named: title), FormulaField(.tags, named: "Tags")] + properties)
  }

  private static func prop(_ number: Int) -> String { "prop(\"0190f3a0-0000-7000-8000-" + String(format: "%012d", number) + "\")" }

  @Test func shouldNamePropertiesByIDInTheStoredForm() throws {
    let text = Self.text(["Price", "Due date"])
    let typed = "prop(\"Due date\") /* prop(\"Price\") */ + PROP( \"Price\" ).round() + \"prop(\\\"Price\\\")\" + prop(\"Name\")"
    let stored = try text.stored(typed)
    #expect(
      stored
        == "\(Self.prop(2)) /* prop(\"Price\") */ + PROP( \"\(FormulaSample.id(1).uuidString.lowercased())\" ).round() + \"prop(\\\"Price\\\")\" + prop(\"title\")")
    #expect(text.displayed(stored) == typed)
  }

  @Test func shouldSurviveARename() throws {
    let stored = try Self.text(["Price", "Due"]).stored("prop(\"Price\") * 2")
    #expect(Self.text(["Cost \"net\"\\\n", "Price"]).displayed(stored) == "prop(\"Cost \\\"net\\\"\\\\\\n\") * 2")
    #expect(try Self.text(["Cost \"net\"\\\n", "Price"]).stored("prop(\"Cost \\\"net\\\"\\\\\\n\") * 2") == stored)
  }

  @Test func shouldTellPropertiesOfOneNameApart() throws {
    let text = Self.text(["Due", "Due", "Due (2)", "Due", "Name"])
    #expect((1...5).map { text.name(of: FormulaSample.key($0)) } == ["Due", "Due (3)", "Due (2)", "Due (4)", "Name"])
    #expect(text.name(of: .title) == "Name (2)")
    for number in 1...5 { #expect(try text.stored(text.displayed(Self.prop(number))) == Self.prop(number)) }
    #expect(try text.stored("prop(\"Name (2)\")") == "prop(\"title\")")
    let error = try #require(throws: FormulaSyntaxError.self) { try text.stored("Due + 1") }
    #expect(error.issue.fault == .ambiguousProperty && error.range == 0..<3)
  }

  @Test func shouldAcceptABareNameThatIsClear() throws {
    let text = Self.text(["Price", "Due date", "Item 2 cost", "day", "Cost and tax", "\u{DC}bersicht"])
    #expect(try text.stored("price * 2") == "\(Self.prop(1)) * 2")
    #expect(try text.stored("Due  date.year() + due date.month()") == "\(Self.prop(2)).year() + \(Self.prop(2)).month()")
    #expect(try text.stored("Item 2 cost+1") == "\(Self.prop(3))+1")
    #expect(try text.stored("Day + day(Due date)") == "\(Self.prop(4)) + day(\(Self.prop(2)))")
    #expect(try text.stored("\u{FC}bersicht ? 1 : 2") == "\(Self.prop(6)) ? 1 : 2")
    #expect(try text.stored("let(price, 1, price)") == "let(price, 1, price)")
    #expect(throws: FormulaSyntaxError.self) { try text.stored("Cost and tax") }
    let error = try #require(throws: FormulaSyntaxError.self) { try text.stored("1 + Due") }
    #expect(error.issue.fault == .unknownName && error.token == "Due")
  }

  @Test func shouldFindANameWhateverItsCaseUnlessTwoFit() throws {
    let text = Self.text(["Price", "PRICE", "Weight"])
    #expect(try text.stored("prop(\"PRICE\")") == Self.prop(2))
    #expect(try text.stored("prop(\" weight \")") == Self.prop(3))
    #expect(throws: FormulaSyntaxError.self) { try text.stored("prop(\"price\")") }
    let error = try #require(throws: FormulaSyntaxError.self) { try text.stored("1 + prop(\"Height\")") }
    #expect(error.issue.fault == .unknownProperty && error.range == 9..<17 && error.token == "\"Height\"")
    #expect(try text.stored("prop(\"title\") + prop(\"\(FormulaSample.id(1).uuidString)\")") == "prop(\"title\") + \(Self.prop(1))")
  }

  @Test func shouldKeepTheIDOfAPropertyThatIsGone() throws {
    let stored = "\(Self.prop(1)) + \(Self.prop(99))"
    let text = Self.text(["Price"])
    let typed = text.displayed(stored)
    #expect(typed == "prop(\"Price\") + prop(\"deleted:\(FormulaSample.id(99).uuidString.lowercased())\")")
    #expect(try text.stored(typed) == stored)
    #expect(text.references(in: typed).map(\.isKnown) == [true, false])
    #expect(try Formula.parse(stored).value(for: FormulaSample.shared.row) == .error("folio.value.absent_property"))
  }

  @Test func shouldShowWhatItCanOfABrokenFormula() {
    let text = Self.text(["Price"])
    #expect(text.displayed("\(Self.prop(1)) + # \(Self.prop(1))") == "prop(\"Price\") + # \(Self.prop(1))")
    #expect(text.displayed("prop(\"Old name\") + (") == "prop(\"Old name\") + (")
    #expect(text.displayed("") == "")
  }

  @Test func shouldPlaceReferencesInUTF16() {
    let typed = "\"\u{1F600}\" + prop(\"Price\") + prop(\"Nope\") + prop(\"Pri"
    let references = Self.text(["Price"]).references(in: typed)
    #expect(references == [FormulaReference(key: FormulaSample.key(1), range: 7..<20, isKnown: true)])
  }

  @Test func shouldReadBackAnyNames() throws {
    try forAll { generator in
      let names = (0..<generator.int(in: 1...6)).map { _ in
        generator.chance(0.3) ? generator.pick(from: ["Due", "due", "Due (2)", "", " "]) : generator.unicodeString(maxLength: 6)
      }
      let text = Self.text(names, title: names.first ?? "")
      let stored = (1...names.count).map(Self.prop).joined(separator: " + ") + " + prop(\"title\") + prop(\"tags\")"
      let displayed = text.displayed(stored)
      let back = try text.stored(displayed)
      #expect(back == stored, "\(names)")
      #expect(text.references(in: displayed).count == names.count + 2)
      #expect(Set(text.fields.map { text.name(of: $0.key) }).count == names.count + 2)
    }
  }
}
