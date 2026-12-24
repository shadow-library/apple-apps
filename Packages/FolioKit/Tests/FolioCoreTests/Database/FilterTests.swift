import Foundation
import ShadowCore
import Testing

@testable import FolioCore

@Suite("Database filters", TestTimeLimit.quick)
struct FilterTests {
  private static let today = DatabaseDay.today
  private static let options: [OptionID] = [.new(), .new()]
  private static let pages: [PageID] = [.new(), .new()]
  private static let tags: [TagID] = [.new(), .new()]
  private static let names = ValueNames(
    options: [options[0]: ("Café", 0), options[1]: ("Bar", 1)], pages: [pages[0]: "Alpha", pages[1]: "Beta"], tags: [tags[0]: "home", tags[1]: "work"])
  private static let gone = OptionID.new()

  struct Case: Sendable {
    let shape: ValueShape
    let value: ComputedValue
    let comparison: FilterOperator
    let operand: FilterOperand
    /// Nil where the condition cannot be asked and so is left out.
    let passes: Bool?

    init(_ shape: ValueShape, _ value: ComputedValue, _ comparison: FilterOperator, _ operand: FilterOperand, _ passes: Bool?) {
      self.shape = shape
      self.value = value
      self.comparison = comparison
      self.operand = operand
      self.passes = passes
    }
  }

  private static func day(_ offset: Int, _ last: Int? = nil) -> ComputedValue { .date(DateValue(today.adding(days: offset), end: last.map { today.adding(days: $0) })) }

  static let text: [Case] = [
    Case(.text, .text("Ein Café"), .contains, .text("CAFE"), true), Case(.text, .text("Ein Café"), .contains, .text("tea"), false),
    Case(.text, .empty, .contains, .text("a"), false), Case(.text, .empty, .notContains, .text("a"), true),
    Case(.text, .text("abc"), .notContains, .text("b"), false), Case(.text, .text("abc"), .equals, .text("ABC"), true), Case(.text, .text("abcd"), .equals, .text("abc"), false),
    Case(.text, .text("abc"), .notEquals, .text("abc"), false), Case(.text, .empty, .notEquals, .text("abc"), true), Case(.text, .text("abc"), .startsWith, .text("AB"), true),
    Case(.text, .text("abc"), .startsWith, .text("bc"), false), Case(.text, .text("abc"), .endsWith, .text("bc"), true), Case(.text, .text("abc"), .endsWith, .text("ab"), false),
    Case(.text, .text(""), .isEmpty, .none, true), Case(.text, .text("a"), .isEmpty, .none, false), Case(.text, .empty, .isNotEmpty, .none, false),
    Case(.text, .text("a"), .isNotEmpty, .none, true), Case(.text, .text("a"), .contains, .text("  "), nil), Case(.text, .text("a"), .contains, .none, nil),
    Case(.text, .text("5"), .equals, .number(5), nil), Case(.text, .text("a"), .greater, .text("b"), nil),
  ]

  static let numbers: [Case] = [
    Case(.number, .number(5), .equals, .number(5), true), Case(.number, .number(5), .notEquals, .number(5), false), Case(.number, .empty, .notEquals, .number(5), true),
    Case(.number, .number(5), .greater, .number(5), false), Case(.number, .number(6), .greater, .number(5), true), Case(.number, .number(5), .greaterOrEqual, .number(5), true),
    Case(.number, .number(4), .less, .number(5), true), Case(.number, .number(5), .less, .number(5), false), Case(.number, .number(5), .lessOrEqual, .number(5), true),
    Case(.number, .empty, .less, .number(5), false), Case(.number, .error("x"), .less, .number(5), false), Case(.number, .number(0), .isEmpty, .none, false),
    Case(.number, .number(5), .contains, .text("5"), nil), Case(.number, .number(5), .within, .span(.thisWeek), nil), Case(.flag, .flag(false), .equals, .flag(false), true),
    Case(.flag, .flag(true), .notEquals, .flag(true), false), Case(.flag, .flag(true), .equals, .flag(false), false), Case(.flag, .flag(true), .greater, .flag(false), nil),
  ]

  static let choices: [Case] = [
    Case(.options, .options([options[0]]), .equals, .options(options), true), Case(.options, .options([options[0]]), .notEquals, .options([options[1]]), true),
    Case(.options, .options(options), .contains, .options([options[1]]), true), Case(.options, .options([options[0]]), .contains, .options([options[1]]), false),
    Case(.options, .empty, .notContains, .options([options[1]]), true), Case(.options, .options([options[0]]), .contains, .options([gone]), nil),
    Case(.options, .options([options[0]]), .notContains, .options([gone]), nil), Case(.options, .options([options[0]]), .contains, .options([gone, options[0]]), true),
    Case(.options, .options([options[0]]), .contains, .text("caf"), true), Case(.options, .options([]), .isEmpty, .none, true),
    Case(.pages, .pages(pages), .contains, .pages([pages[1]]), true), Case(.pages, .pages([pages[0]]), .notContains, .pages([pages[0]]), false),
    Case(.pages, .pages([pages[0]]), .contains, .pages([.new()]), nil), Case(.pages, .pages([pages[0]]), .contains, .text("alp"), true),
    Case(.tags, .tags([tags[0]]), .contains, .tags(tags), true), Case(.tags, .empty, .isNotEmpty, .none, false), Case(.tags, .tags([tags[0]]), .contains, .tags([tags[1]]), false),
    Case(.files, .files([]), .isEmpty, .none, true), Case(.list, .list([.number(1), .number(7)]), .greater, .number(5), true),
    Case(.list, .list([.number(1), .text("Seven")]), .contains, .text("sev"), true), Case(.list, .list([.number(1)]), .notContains, .text("sev"), true),
    Case(.unknown, .text("abc"), .contains, .text("b"), true), Case(.unknown, .number(5), .equals, .text("5"), true),
  ]

  static let dates: [Case] = [
    Case(.date, day(0), .equals, .day(today), true), Case(.date, day(-1, 1), .equals, .relativeDay(.today), true), Case(.date, day(1), .equals, .relativeDay(.today), false),
    Case(.date, day(-1, 1), .notEquals, .relativeDay(.today), false), Case(.date, day(-1, 5), .before, .relativeDay(.today), true),
    Case(.date, day(0), .before, .day(today), false),
    Case(.date, day(0), .onOrBefore, .day(today), true), Case(.date, day(1), .onOrBefore, .day(today), false), Case(.date, day(1), .after, .day(today), true),
    Case(.date, day(0), .after, .day(today), false), Case(.date, day(0), .onOrAfter, .day(today), true), Case(.date, .empty, .onOrAfter, .day(today), false),
    Case(.date, day(6), .within, .span(.thisWeek), true), Case(.date, day(7), .within, .span(.thisWeek), false), Case(.date, day(-3, 2), .within, .span(.thisWeek), true),
    Case(.date, day(-3), .within, .span(.pastWeek), true), Case(.date, day(-7), .within, .span(.pastWeek), false), Case(.date, day(1), .within, .span(.nextWeek), true),
    Case(.date, day(0), .within, .day(today), nil), Case(.date, day(0), .equals, .number(1), nil),
  ]

  @Test(arguments: [text, numbers, choices, dates])
  func shouldDecideEveryCase(cases: [Case]) {
    let context = DatabaseContext(today: Self.today)
    for (index, item) in cases.enumerated() {
      let test = PreparedFilter.test(item.comparison, item.operand, on: item.shape, context, Self.names)
      #expect(test.map { $0(item.value) } == item.passes, "\(index): \(item.shape) \(item.value) \(item.comparison) \(item.operand)")
    }
  }

  @Test func shouldAskEveryOperatorItOffersWithItsKindOfOperand() {
    let context = DatabaseContext(today: Self.today)
    let operands: [FilterOperandKind: FilterOperand] = [
      .none: .none, .text: .text("a"), .number: .number(1), .flag: .flag(true), .options: .options(Self.options), .pages: .pages(Self.pages), .tags: .tags(Self.tags),
      .day: .relativeDay(.today), .span: .span(.thisYear),
    ]
    for shape in ValueShape.allCases {
      for comparison in FilterOperator.offered(for: shape) {
        let operand = operands[comparison.operandKind(for: shape)] ?? .none
        #expect(PreparedFilter.test(comparison, operand, on: shape, context, Self.names) != nil, "\(shape) \(comparison)")
      }
    }
    #expect(FilterOperator.offered(for: PropertyType.select).first == .equals && FilterOperator.offered(for: PropertyType.multiSelect).first == .contains)
  }

  @Test func shouldLeaveOutWhatCannotBeAsked() {
    let context = DatabaseContext(today: Self.today)
    let title = FilterNode.condition(FilterCondition(.title, .contains, .text("a")))
    let unfinished = FilterNode.condition(FilterCondition(.title, .contains))
    let gone = FilterNode.condition(FilterCondition(.property(.new()), .isEmpty))
    func passes(_ filter: FilterNode?, _ title: String) -> Bool {
      PreparedFilter(filter, context: context, names: Self.names) { $0 == .title ? .text : nil }.passes { _ in .text(title) }
    }
    #expect(passes(nil, "b") && passes(unfinished, "b") && passes(.any([unfinished, gone]), "b") && passes(.all([]), "b"))
    #expect(!passes(.any([title, unfinished]), "b") && passes(.any([title, unfinished]), "a"))
    #expect(!passes(.all([title, gone]), "b") && passes(.all([title, gone]), "a"))
    let short = FilterNode.condition(FilterCondition(.title, .equals, .text("ab")))
    #expect(passes(.all([title, .any([short, .condition(FilterCondition(.title, .endsWith, .text("c")))])]), "abc"))
    #expect(!passes(.all([title, .any([short, .all([title, .condition(FilterCondition(.title, .endsWith, .text("d")))])])]), "abc"))
  }

  @Test func shouldCountDaysFromToday() {
    let expected: [(RelativeDay, String)] = [
      (.today, "2026-03-09"), (.tomorrow, "2026-03-10"), (.yesterday, "2026-03-08"), (.weekAgo, "2026-03-02"), (.weekAhead, "2026-03-16"), (.monthAgo, "2026-02-09"),
      (.monthAhead, "2026-04-09"),
    ]
    for (day, text) in expected { #expect(day.day(from: Self.today).description == text) }
    let spans: [(RelativeSpan, String, String)] = [
      (.thisWeek, "2026-03-08", "2026-03-14"), (.pastWeek, "2026-03-03", "2026-03-09"), (.nextWeek, "2026-03-09", "2026-03-15"), (.thisMonth, "2026-03-01", "2026-03-31"),
      (.pastMonth, "2026-02-10", "2026-03-09"), (.nextMonth, "2026-03-09", "2026-04-08"), (.thisYear, "2026-01-01", "2026-12-31"), (.pastYear, "2025-03-10", "2026-03-09"),
      (.nextYear, "2026-03-09", "2027-03-08"),
    ]
    #expect(expected.count == RelativeDay.allCases.count && spans.count == RelativeSpan.allCases.count)
    for (span, first, last) in spans {
      let days = span.days(from: Self.today, firstWeekday: 7)
      #expect([days.lowerBound.description, days.upperBound.description] == [first, last], "\(span)")
    }
    for edge in [CivilDate(dayNumber: .min / 2), CivilDate(dayNumber: .max / 2)] {
      for span in RelativeSpan.allCases { #expect(abs(span.days(from: edge, firstWeekday: 1).lowerBound.dayNumber - edge.dayNumber) <= 366, "\(span)") }
    }
  }
}

@Suite("Cell conversion", TestTimeLimit.quick)
struct CellConversionTests {
  private static let property = PropertyID.new()
  private static let options = ["Red", "Blue, light", "5"].enumerated().map {
    OptionRecord(id: .new(), property: property, name: $1, rank: Rank.between(nil, nil, count: 3)?[$0] ?? .first)
  }
  private static let page = PageID.new()

  private static func value(_ cell: CellValue?, _ type: PropertyType) -> ComputedValue {
    CellConversion.value(of: cell, as: type, options: options) { $0 == page ? "Linked" : nil }
  }

  @Test func shouldReadAnyValueAsAnyType() {
    let day = DateValue(DatabaseDay.today, minute: 61)
    let samples: [(CellValue, PropertyType, ComputedValue)] = [
      (.number(5), .text, .text("5")), (.number(5), .select, .options([Self.options[2].id])), (.number(0), .checkbox, .flag(false)), (.number(5), .date, .empty),
      (.words("Blue, light"), .select, .options([Self.options[1].id])), (.words("red, 5, red, green"), .multiSelect, .options([Self.options[0].id, Self.options[2].id])),
      (.words("5"), .number, .number(5)), (.words("done"), .checkbox, .flag(true)), (.words("2026-3-9 1:01"), .date, .date(day)), (.words("x"), .relation, .empty),
      (.option(Self.options[0].id), .text, .text("Red")), (.option(Self.options[2].id), .number, .number(5)),
      (.option(Self.options[0].id), .multiSelect, .options([Self.options[0].id])),
      (.options(Self.options.map(\.id)), .status, .options([Self.options[0].id])), (.option(.new()), .select, .empty), (.option(.new()), .text, .empty),
      (.date(day), .text, .text("2026-03-09T01:01")), (.checkbox(true), .number, .number(1)), (.checkbox(true), .text, .text("true")), (.url("a.b"), .email, .text("a.b")),
      (.relation([Self.page, .new()]), .text, .text("Linked")), (.relation([]), .relation, .empty), (.files([]), .files, .empty), (.unknown("x"), .text, .unsupported),
    ]
    for (cell, type, expected) in samples { #expect(Self.value(cell, type) == expected, "\(cell) as \(type)") }
    #expect(Self.value(nil, .checkbox) == .flag(false) && Self.value(nil, .text) == .empty && Self.value(.number(1), .rollup) == .empty)
  }

  @Test func shouldReadNumbersAsTheyAreWritten() {
    let samples: [(String, String?, String?)] = [
      ("1234.5", nil, "1234.5"), ("1,234.5", nil, "1234.5"), ("1.234,5", nil, "1234.5"), ("1,234", nil, "1234"), ("1,5", nil, "1.5"), ("1 234,50", nil, "1234.5"),
      ("1.234", "de_DE", "1234"), ("1.234", "en_US", "1.234"), ("1,5", "en_US", "1.5"), ("12,34,567", nil, "1234567"), ("$1,000", nil, "1000"), ("-€ 5", nil, "-5"),
      ("12 %", nil, "0.12"), ("(5)", nil, nil), ("1e3", nil, "1000"), ("--5", nil, nil), ("", nil, nil), (".5", nil, "0.5"), ("5.", nil, "5"), ("1.2.3", nil, nil),
      ("12 34", nil, nil), ("٣", nil, "3"), ("½", nil, nil), ("1'000", nil, "1000"), ("5 apples", nil, nil), ("%", nil, nil), ("\u{2212}3", nil, "-3"),
    ]
    for (text, locale, expected) in samples {
      let number = CellConversion.number(in: text, locale: locale.map { Locale(identifier: $0) })
      #expect(number.map(DecimalText.string) == expected, "\(text) \(locale ?? "")")
    }
  }

  @Test func shouldReadDatesWrittenYearFirst() {
    let samples: [(String, String?)] = [
      ("2026-03-09", "2026-03-09"), (" 2026/3/9 ", "2026-03-09"), ("2026.03.09 9:05", "2026-03-09T09:05"), ("2026-03-09T09:05:30", "2026-03-09T09:05"),
      ("2026-03-09 → 2026-03-11 10:00", "2026-03-09/2026-03-11T10:00"), ("2026-03-09/2026-03-10", "2026-03-09/2026-03-10"), ("2026-02-30", nil), ("9.3.2026", nil), ("soon", nil),
      ("2026-03-09 25:00", nil), ("2026-03-09 → ", nil),
    ]
    for (text, expected) in samples { #expect(CellConversion.date(in: text)?.text == expected, "\(text)") }
  }

  @Test func shouldNeverFailWhateverIsStored() {
    let cells: [CellValue?] = [
      nil, .words(""), .words(String(repeating: "9", count: 5000)), .words("👩‍👩‍👧"), .number(Decimal(string: "1e100") ?? 0), .option(.new()), .options([]),
      .date(DateValue(DatabaseDay.today)),
      .checkbox(true), .url(""), .email("e"), .phone("5"), .files([]), .relation([.new()]), .unknown(["new": 1]),
    ]
    for cell in cells { for type in PropertyType.allCases { _ = Self.value(cell, type) } }
  }
}
