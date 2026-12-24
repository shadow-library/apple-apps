import Foundation
import ShadowCore
import ShadowSync
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("TemplateFiller", TestTimeLimit.quick)
struct TemplateFillerTests {
  static let form = [
    FormField(key: "client", label: "Client"), FormField(key: "due", label: "Due", type: .date), FormField(key: "count", label: "Count", type: .number),
    FormField(key: "paid", label: "Paid", type: .toggle), FormField(key: "empty", label: "Empty"), FormField(key: "no_date", label: "No date", type: .date),
  ]
  static let answers: FormAnswers = ["client": .text("Ærø & Co"), "due": .date(DateValue(.on("2026-12-31"))), "count": .number(Decimal(string: "2.5") ?? 0), "paid": .flag(true)]

  static func filler(_ context: TemplateContext = .sample) -> TemplateFiller {
    let resolver = TemplateResolver(form: form, answers: answers, context: context, title: "My page")
    return TemplateFiller(language: context.language, value: resolver.value(of:))
  }

  @Test(arguments: [
    ("{{today}}", "March 9, 2026"), ("{{now}}", "March 9, 2026 9:05 AM"), ("{{time}}", "9:05 AM"), ("{{date}}", "March 9, 2026"), ("{{date:+7d}}", "March 16, 2026"),
    ("{{date:-1w}}", "March 2, 2026"), ("{{date:+99999y}}", "March 9, 9999"), ("{{date:+1m}}", "April 9, 2026"), ("{{date:+1y -1d}}", "March 8, 2027"),
    ("{{today:+22d|d MMM}}", "31 Mar"), ("{{weekday}}", "Monday"),
    ("{{weekday:+1d}}", "Tuesday"), ("{{week}}", "11"), ("{{month}}", "March"), ("{{month|MM}}", "03"), ("{{year}}", "2026"), ("{{year:+1y}}", "2027"), ("{{title}}", "My page"),
    ("{{parent}}", "Projects"), ("{{today|yyyy-MM-dd}}", "2026-03-09"), ("{{ today | EEE }}", "Mon"), ("{{TODAY|EEE|upper}}", "MON"), ("{{client}}", "Ærø & Co"),
    ("{{Client|upper}}", "ÆRØ & CO"), ("{{due|yy}}", "26"), ("{{due:+1d}}", "January 1, 2027"), ("{{count}}", "2.5"), ("{{paid}}", "Yes"), ("{{empty}}", ""),
    ("{{empty|default:none}}", "none"),
    ("{{client|default:none}}", "Ærø & Co"), ("{{no_date|yyyy}}", ""), ("{{no_date|yyyy|default:some day}}", "some day"), ("{{no_date:+1d}}", ""),
    ("a{{empty}}b {{year}}!", "ab 2026!"),
    ("{{today|d 'of' MMMM}}", "9 of March"), ("{{today|''yy}}", "'26"),
  ])
  func shouldFillInAVariable(_ text: String, _ expected: String) { #expect(Self.filler().fill(text) == expected) }

  @Test(arguments: [
    "{{nobody}}", "{{today|shout}}", "{{client|yyyy}}", "{{client:+1d}}", "{{date:soon}}", "{{}}", "{{ }}", "{{today", "{today}", "{{to day}}", "{{today|}}", "{{a\nb}}", "}}{{",
    "{{today|--}}",
    "function() {{ return 1; }}", "{{today|'open}}",
  ])
  func shouldLeaveWhatIsNoVariableAsTyped(_ text: String) { #expect(Self.filler().fill(text) == text) }

  @Test func shouldKeepEscapedBracesAndBracesAroundAVariable() {
    #expect(Self.filler().fill(#"\{{today}} is {{year}}"#) == "{{today}} is 2026")
    #expect(Self.filler().fill(#"\{{nobody}}"#) == "{{nobody}}")
    #expect(Self.filler().fill("{{{year}}}") == "{2026}")
    #expect(Self.filler().fill("{{{{year}}}}") == "{{2026}}")
  }

  @Test func shouldNeverFillInWhatAnAnswerHolds() {
    let resolver = TemplateResolver(form: Self.form, answers: ["client": .text("{{today}} {{client}}")], context: .sample)
    #expect(TemplateFiller(language: .english, value: resolver.value(of:)).fill("for {{client}}") == "for {{today}} {{client}}")
  }

  @Test func shouldFillInAVariableSplitOverStyles() {
    let bold = InlineStyle(marks: .bold)
    let red = InlineStyle(color: .red)
    let text = RichText([InlineSpan("For ", red), InlineSpan("{", bold), InlineSpan("{cli"), InlineSpan("ent}", red), InlineSpan("} now")])
    #expect(Self.filler().fill(text).spans == [InlineSpan("For ", red), InlineSpan("Ærø & Co", bold), InlineSpan(" now")])
  }

  @Test func shouldMakeADateAMentionOnlyWhereTextCanHoldOne() throws {
    let day = DateValue(.on("2026-03-09"))
    let bold = InlineStyle(marks: .bold)
    let filled = Self.filler().fill(RichText([InlineSpan("Due "), InlineSpan("{{today}}", bold), InlineSpan(" or {{today|yyyy}}")]))
    #expect(filled.spans == [InlineSpan("Due "), InlineSpan("March 9, 2026", InlineStyle(marks: .bold, target: .date(day))), InlineSpan(" or 2026")])
    #expect(Self.filler().fill("{{now}}").targets == [.date(DateValue(.on("2026-03-09"), minute: 545))])
    #expect(Self.filler().fill(RichText("{{today}}", InlineStyle(marks: .code))).spans == [InlineSpan("March 9, 2026", InlineStyle(marks: .code))])
    let code = Self.filler().fill(Block(.code, "let day = \"{{today}}\""))
    #expect(code.text == RichText("let day = \"March 9, 2026\""))
    let link = Self.filler().fill(RichText("on {{today}}", InlineStyle(target: .url("https://example.com/{{year}}"))))
    #expect(link.spans == [InlineSpan("on March 9, 2026", InlineStyle(target: .url("https://example.com/2026")))])
  }

  @Test func shouldKeepAMentionWhole() {
    let page = PageID(UUID.v7())
    let mention = InlineStyle(target: .page(page))
    let filled = Self.filler().fill(RichText([InlineSpan("See {{"), InlineSpan("Notes {{year}} here", mention), InlineSpan("year}}")]))
    #expect(filled.spans == [InlineSpan("See {{"), InlineSpan("Notes 2026 here", mention), InlineSpan("year}}")])
    #expect(Self.filler().fill(RichText("{{empty}}", mention)).spans == [InlineSpan("{{empty}}", mention)])
  }

  @Test func shouldEscapeWhatGoesIntoAnAddress() {
    #expect(Self.filler().fillAddress("https://example.com/find?q={{client}}&y={{year}}") == "https://example.com/find?q=%C3%86r%C3%B8%20%26%20Co&y=2026")
    let resolver = TemplateResolver(form: Self.form, answers: ["client": .text(" https://example.com/?a=1&b=2 ")], context: .sample)
    #expect(TemplateFiller(language: .english, value: resolver.value(of:)).fillAddress("{{client}}") == "https://example.com/?a=1&b=2")
  }

  @Test func shouldFillInEveryTextOfABlock() {
    var attributes = BlockAttributes()
    attributes.caption = "By {{client}}"
    attributes.cells = ["a": "{{year}}", "b": "plain"]
    attributes.members["cells"] = attributes.members["cells"].map { cells in .object((cells.objectValue ?? [:]).merging(["c": .object(["newer": true])]) { $1 }) }
    attributes.url = "https://example.com/{{year}}"
    attributes.linkTitle = "{{title}}"
    attributes.linkSummary = "In {{parent}}"
    attributes.members["later"] = "{{year}}"
    let filled = Self.filler().fill(Block(.bookmark, attributes: attributes)).attributes
    #expect(filled.caption == "By Ærø & Co" && filled.cells == ["a": "2026", "b": "plain"])
    #expect(filled.members["cells"]?["c"] == .object(["newer": true]) && filled.members["later"] == "{{year}}")
    #expect(filled.url == "https://example.com/2026" && filled.linkTitle == "My page" && filled.linkSummary == "In Projects")
  }

  @Test func shouldTurnAVariableInACellIntoAValueOfItsColumn() {
    let database = PageID(UUID.v7())
    let option = OptionRecord(id: OptionID(UUID.v7()), property: PropertyID(UUID.v7()), name: "ærø & co", rank: .first)
    func filled(_ text: RichText, _ type: PropertyType) -> CellValue? {
      let property = PropertyRecord(id: option.property, database: database, name: "", type: type, rank: .first)
      return Self.filler().fill(.text(text), of: property, options: [option])
    }
    #expect(filled("{{date:+1d}}", .date) == .date(DateValue(.on("2026-03-10"))))
    #expect(filled("{{year}}-{{month|MM}}-01", .date) == .date(DateValue(.on("2026-03-01"))))
    #expect(filled("{{count}}", .number) == .number(Decimal(string: "2.5") ?? 0))
    #expect(filled("{{paid}}", .checkbox) == .checkbox(true))
    #expect(filled("{{client}}", .select) == .option(option.id))
    #expect(filled("{{client}}", .multiSelect) == .options([option.id]))
    #expect(filled("{{title}}", .select) == .text("My page"), "a choice that is not there stays as text")
    #expect(filled("{{empty}}", .date) == nil)
    #expect(filled("{{nobody}}", .date) == .text("{{nobody}}"))
    #expect(filled("typed", .date) == .text("typed"))
    #expect(filled("{{client}} {{year}}", .text) == .text("Ærø & Co 2026"))
  }

  @Test func shouldUseTheLanguageItIsGiven() {
    var context = TemplateContext.sample
    context.language = TemplateLanguage(Locale(identifier: "de_DE"), yes: "Ja", no: "Nein")
    let filler = Self.filler(context)
    #expect(filler.fill("{{weekday}}, {{today}} {{month}} {{count}} {{paid}}") == "Montag, 9. März 2026 März 2,5 Ja")
    #expect(filler.fill("{{time}}") == "09:05" || filler.fill("{{time}}") == "9:05")
    context.language = TemplateLanguage(Locale(identifier: "ru_RU"))
    #expect(Self.filler(context).fill("{{month}} {{today|d MMMM}}") == "март 9 марта")
    context.language = TemplateLanguage(Locale(identifier: "th_TH"))
    #expect(Self.filler(context).fill("{{today|yyyy}}") == "2026")
    context.language = TemplateLanguage(months: [], shortMonths: [], weekdays: [], shortWeekdays: [], datePattern: "nonsense")
    #expect(Self.filler(context).fill("{{today}} {{month}}") == "2026-03-09 3")
  }

  @Test func shouldLeaveARecurringPageWithoutATime() {
    var context = TemplateContext.sample
    context.minute = nil
    #expect(Self.filler(context).fill("{{now}}|{{time}}|") == "March 9, 2026||")
  }

  @Test func shouldKeepEveryWordOfARandomTextAroundVariables() throws {
    try forAll { generator in
      var expected = [InlineSpan]()
      var spans = [InlineSpan]()
      for _ in 0..<generator.int(in: 0...8) {
        let style = InlineStyle(marks: TextMarks(rawValue: generator.int(in: 0...15)), color: generator.chance(0.3) ? .red : nil)
        let literal = String(String.UnicodeScalarView(generator.unicodeString(maxLength: 12).unicodeScalars.filter { !"{}\\".unicodeScalars.contains($0) }))
        spans.append(InlineSpan(literal, style))
        expected.append(InlineSpan(literal, style))
        guard generator.chance(0.6) else { continue }
        spans.append(InlineSpan("{{client", style))
        spans.append(InlineSpan("}}", InlineStyle(marks: .underline)))
        expected.append(InlineSpan("Ærø & Co", style))
      }
      let filled = Self.filler().fill(RichText(spans))
      try #require(filled.plain.unicodeScalars.elementsEqual(RichText(expected).plain.unicodeScalars))
      try #require(filled.length == RichText(expected).length)
    }
  }

  @Test func shouldReadALongTextOfOpenBracesQuickly() {
    let text = String(repeating: "{{a ", count: 50_000) + "{{year}}"
    #expect(Self.filler().fill(text).hasSuffix("{{a 2026"))
  }
}

@Suite("DatePattern", TestTimeLimit.quick)
struct DatePatternTests {
  @Test(arguments: [
    ("2026-01-01", 2026, 1), ("2025-12-29", 2026, 1), ("2024-12-31", 2025, 1), ("2023-01-01", 2022, 52), ("2020-12-31", 2020, 53), ("2021-01-03", 2020, 53),
    ("2026-03-09", 2026, 11),
  ])
  func shouldNumberWeeksAsISODoes(_ day: String, _ year: Int, _ week: Int) {
    #expect(CivilDate.on(day).isoWeek == (year, week))
  }

  @Test func shouldWriteTimesAndRanges() throws {
    func text(_ pattern: String, _ minute: Int) throws -> String { try #require(DatePattern(pattern)).text(for: DateValue(.on("2026-03-09"), minute: minute), in: .english) }
    #expect(try text("HH:mm", 0) == "00:00" && text("h:mm a", 0) == "12:00 AM")
    #expect(try text("h a", 12 * 60) == "12 PM" && text("hh.mm a", 23 * 60 + 7) == "11.07 PM")
    let range = DateValue(.on("2026-03-09"), end: .on("2026-04-01"))
    #expect(try #require(DatePattern("d MMM")).text(for: range, in: .english) == "9 Mar – 1 Apr")
    #expect(TemplateLanguage.english.text(of: range) == "March 9, 2026 – April 1, 2026")
  }
}
