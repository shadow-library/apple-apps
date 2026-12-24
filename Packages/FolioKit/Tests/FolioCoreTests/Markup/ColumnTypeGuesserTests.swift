import Foundation
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("Written dates", TestTimeLimit.quick)
struct WrittenDateTests {
  @Test(arguments: [
    ("2026-03-09", "2026-03-09"), ("2026/3/9", "2026-03-09"), ("2026-03-09T09:30", "2026-03-09T09:30"), ("2026-03-09 09:30:15", "2026-03-09T09:30"),
    ("2026-03-09T09:30:15.123Z", "2026-03-09T09:30"),
    ("March 9, 2026", "2026-03-09"), ("March 9, 2026 9:30 AM", "2026-03-09T09:30"), ("Mar 9, 2026, 12:05 PM", "2026-03-09T12:05"), ("March 9, 2026 12:05 AM", "2026-03-09T00:05"),
    ("9 March 2026", "2026-03-09"), ("9 Mar. 2026", "2026-03-09"), ("09-Mar-2026", "2026-03-09"), ("Monday, March 9th, 2026 at 9 pm", "2026-03-09T21:00"),
    ("Sept 1, 2026", "2026-09-01"), ("9.3.2026", "2026-03-09"),
    ("March 9, 2026 → March 12, 2026", "2026-03-09/2026-03-12"), ("March 9, 2026 9:30 AM → 11:00 AM", "2026-03-09T09:30/2026-03-09T11:00"),
    ("March 9, 2026 9:30 AM (GMT+1) → March 10, 2026 8:00 AM (GMT+1)", "2026-03-09T09:30/2026-03-10T08:00"),
    ("2026-03-09 → 2026-03-12", "2026-03-09/2026-03-12"), ("Mar 9, 2026 at 9:00\u{202F}AM – Mar 11, 2026 at 5:30\u{202F}PM", "2026-03-09T09:00/2026-03-11T17:30"),
    ("@March 9, 2026".replacing("@", with: ""), "2026-03-09"),
  ])
  func shouldReadWhatPeopleAndProgramsWrite(_ text: String, _ wanted: String) { #expect(WrittenDate.value(of: text)?.text == wanted) }

  @Test(arguments: [
    "", "2026", "March 2026", "3/9/26", "2026-13-01", "2026-02-30", "February 30, 2026", "32 March 2026", "March 9", "2026-03-09T25:00", "2026-03-09 9:60",
    "March 9, 2026 13:00 PM", "Marching 9, 2026",
    "2026-03-09 and more", "March 12, 2026 → March 9, 2026", "→ 2026-03-09", "2026-03-09 →", "1.2.3.2026", "٩ March 2026",
  ])
  func shouldRefuseWhatIsNoDate(_ text: String) { #expect(WrittenDate(text) == nil && WrittenDate.value(of: text) == nil) }

  @Test func shouldLeaveOpenWhichNumberIsTheMonth() throws {
    let date = try #require(WrittenDate("3/9/2026"))
    #expect(date.isOpen)
    #expect(date.value(.monthFirst)?.text == "2026-03-09")
    #expect(date.value(.dayFirst)?.text == "2026-09-03")
    #expect(WrittenDate.value(of: "3/9/2026") == nil)
    #expect(try #require(WrittenDate("9/9/2026")).isOpen == false)
    #expect(try #require(WrittenDate("13/2/2026")).value(.monthFirst) == nil)
  }

  @Test func shouldMoveATimeWithAnOffset() throws {
    let zone = try #require(TimeZone(identifier: "Asia/Tokyo"))
    #expect(try #require(WrittenDate("2026-03-09T20:30Z")).value(.monthFirst, zone: zone)?.text == "2026-03-10T05:30")
    #expect(try #require(WrittenDate("2026-03-09T20:30-05:00")).value(.monthFirst, zone: zone)?.text == "2026-03-10T10:30")
    #expect(try #require(WrittenDate("2026-03-09T20:30")).value(.monthFirst, zone: zone)?.text == "2026-03-09T20:30")
  }
}

@Suite("Written numbers", TestTimeLimit.quick)
struct WrittenNumberTests {
  private func text(_ text: String, _ sign: WrittenNumber.DecimalSign) -> String? { WrittenNumber(text)?.value(sign).map(DecimalText.string) }

  @Test(
    arguments: [
      ("0", "0", "0"), ("-5", "-5", "-5"), ("+5", "5", "5"), ("\u{2212}5", "-5", "-5"), ("1.5", "1.5", nil), ("1,5", nil, "1.5"), ("1,234", "1234", "1.234"),
      ("1.234", "1.234", "1234"),
      ("1,234.50", "1234.5", nil), ("1.234,50", nil, "1234.5"), ("1 234 567", "1234567", "1234567"), ("1'234.5", "1234.5", nil), ("12,34,567.8", "1234567.8", nil),
      ("(5.25)", "-5.25", nil), (".5", "0.5", nil),
      ("12%", "0.12", "0.12"), ("12.5 %", "0.125", nil), ("$3", "3", "3"), ("-$1,200", "-1200", "-1.2"), ("$-3", "-3", "-3"), ("3,50 €", nil, "3.5"), ("EUR 7", "7", "7"),
      ("7 USD", "7", "7"), ("1.5e-3", "0.0015", nil), ("2E3", "2000", "2000"),
      ("0.10000000000000000001", "0.10000000000000000001", nil), ("-0", "0", "0"), ("999999999999999", "999999999999999", "999999999999999"),
    ] as [(String, String?, String?)])
  func shouldReadBothWays(_ written: String, _ point: String?, _ comma: String?) {
    #expect(text(written, .point) == point)
    #expect(text(written, .comma) == comma)
  }

  @Test(arguments: [
    "", "-", "a", "5a", "1.2.3", "1,23,45", "12:30", "007", "0123", "1234567890123456", "555 123 4567", "1 2", "5.", "%", "$", "$5%", "5 5%", "1e", "e5", "1e999", "٣", "½",
    "1_000", "--5", "5-", "$ 5 €", "Infinity", "0x10", "1,2,3",
  ])
  func shouldRefuseWhatIsNoNumber(_ text: String) { #expect(WrittenNumber(text) == nil) }

  @Test func shouldKnowItsCurrency() {
    #expect(["$1", "1 €", "£1", "R$ 1", "CHF 1", "1 zł", "1"].map { WrittenNumber($0)?.currency } == ["USD", "EUR", "GBP", "BRL", "CHF", "PLN", nil])
  }
}

@Suite("Column types", TestTimeLimit.quick)
struct ColumnTypeGuesserTests {
  private func guess(_ texts: [String], _ change: (inout ColumnTypeGuesser.Options) -> Void = { _ in }) -> ColumnReading {
    var options = ColumnTypeGuesser.Options()
    change(&options)
    return ColumnTypeGuesser.guess(texts, options: options)
  }

  private func numbers(_ reading: ColumnReading) -> [String?] { reading.entries.map { if case .value(.number(let number)) = $0 { DecimalText.string(number) } else { nil } } }
  private func dates(_ reading: ColumnReading) -> [String?] { reading.entries.map { if case .value(.date(let date)) = $0 { date.text } else { nil } } }

  @Test(arguments: [
    (["1", "", "2.5"], PropertyType.number), (["Yes", "No", "Yes"], .checkbox), (["true", "FALSE"], .checkbox), (["x", "", "x"], .checkbox), (["x", "x"], .text),
    (["Yes", "", "No"], .text), (["y"], .text),
    (["1", "0", "1"], .number), (["2026-03-09", "March 9, 2026"], .date), (["https://a.example/b", "http://c.example"], .url), (["www.a.example/x", "https://b.example"], .url),
    (["a@b.example", "mailto:c@d.example"], .email),
    (["+49 30 123456", "(555) 123-4567"], .phone), (["555-123-4567", "1-555-123-4567"], .phone), (["030 123456"], .phone), (["5551234567"], .number), (["007", "012"], .text),
    (["192.168.0.10", "10.0.0.1"], .text), (["9780306406157"], .number),
    (["Red", "Blue", "Red", "Blue"], .select), (["Red", "Blue"], .text), (["a, b", "b, c", "a", "c"], .multiSelect),
    (["Berlin, Germany", "Rome, Italy", "Berlin, Germany", "Rome, Italy"], .select),
    (["Hello, world", "Well, yes"], .text), (["1", "two"], .text), (["", " "], .text), ([], .text), (["1.2.3", "1.2.4"], .text), (["12:30"], .text), (["example"], .text),
    (["C++", "C", "C++", "C"], .select),
  ])
  func shouldTellTheType(_ texts: [String], _ type: PropertyType) {
    let reading = guess(texts)
    #expect(reading.type == type)
    #expect(reading.entries.count == texts.count)
    #expect(reading.unreadableCount == 0)
  }

  @Test func shouldDecideTheDecimalSignForTheWholeColumn() {
    #expect(numbers(guess(["1,234", "2,500"])) == ["1234", "2500"])
    #expect(numbers(guess(["1,234", "2,5"])) == ["1.234", "2.5"])
    #expect(numbers(guess(["1.234", "5.678.900"])) == ["1234", "5678900"])
    #expect(numbers(guess(["1,234", "2,500"]) { $0.prefersDecimalComma = true }) == ["1.234", "2.5"])
    #expect(numbers(guess(["1,234.5", "2,500"]) { $0.prefersDecimalComma = true }) == ["1234.5", "2500"])
    #expect(guess(["1,5", "1.5"]).type == .text)
  }

  @Test func shouldKeepHowNumbersLook() {
    let money = guess(["$1,200.50", "$3.00", "-$0.10"])
    #expect(money.config.numberStyle == .currency && money.config.currency == "USD" && money.config.decimals == 2)
    let parts = guess(["12%", "7.5%"])
    #expect(parts.config.numberStyle == .percent && parts.config.decimals == nil)
    #expect(numbers(parts) == ["0.12", "0.075"])
    #expect(guess(["1,200", "3"]).config.numberStyle == .grouped)
    #expect(guess(["1200", "3"]).config == PropertyConfig())
    #expect(guess(["$5", "€5"]).type == .text)
    #expect(guess(["5%", "5"]).type == .text)
    #expect(guess(["$5", "7"]).config.currency == "USD")
  }

  @Test func shouldDecideTheOrderOfDaysForTheWholeColumn() {
    #expect(dates(guess(["3/9/2026", "3/25/2026"])) == ["2026-03-09", "2026-03-25"])
    #expect(dates(guess(["3/9/2026", "25/3/2026", ""])) == ["2026-09-03", "2026-03-25", nil])
    #expect(guess(["3/9/2026", "4/9/2026"]).type == .text)
    #expect(guess(["3/25/2026", "25/3/2026"]).type == .text)
    #expect(dates(guess(["3/9/2026", "4/9/2026"]) { $0.dayOrder = .dayFirst }) == ["2026-09-03", "2026-09-04"])
    #expect(dates(guess(["3/9/2026", "3/25/2026"]) { $0.dayOrder = .dayFirst }) == ["2026-03-09", "2026-03-25"])
    #expect(dates(guess(["3/3/2026", "4/4/2026"])) == ["2026-03-03", "2026-04-04"])
  }

  @Test func shouldSayWhetherDatesHaveTimes() {
    #expect(guess(["2026-03-09", "2026-03-09 9:30 AM"]).config.includesTime)
    #expect(!guess(["2026-03-09"]).config.includesTime)
  }

  @Test func shouldNameOptionsInTheirOrder() {
    let reading = guess(["b, a", "c, b", "", "a", "b, c, b"])
    #expect(reading.type == .multiSelect)
    #expect(reading.optionNames == ["b", "a", "c"])
    #expect(reading.entries == [.options(["b", "a"]), .options(["c", "b"]), .empty, .options(["a"]), .options(["b", "c"])])
  }

  @Test func shouldNotMakeHundredsOfOptions() {
    let names = (0..<60).map { "Name \($0)" }
    #expect(guess(names + names).type == .text)
    #expect(guess(Array(repeating: String(repeating: "long ", count: 9), count: 8)).type == .text)
  }

  @Test func shouldReadAColumnAsTheTypeTheOwnerChose() {
    let reading = ColumnTypeGuesser.read(["5", "five", ""], as: .number)
    #expect(reading.type == .number)
    #expect(reading.entries == [.value(.number(5)), .unreadable, .empty])
    #expect(reading.unreadableCount == 1)
    #expect(ColumnTypeGuesser.read(["Open", "Done"], as: .status).optionNames == ["Open", "Done"])
    #expect(ColumnTypeGuesser.read(["a, b"], as: .select).optionNames == ["a, b"])
    #expect(ColumnTypeGuesser.read(["Yes", "maybe"], as: .checkbox).entries == [.value(.checkbox(true)), .unreadable])
    #expect(ColumnTypeGuesser.read(["1"], as: .formula).type == .text)
    #expect(ColumnTypeGuesser.read([" a ", "1"], as: .text).entries == [.value(.text("a")), .value(.text("1"))])
    for type in PropertyType.allCases { #expect(ColumnTypeGuesser.read(["", "x", "\u{0}"], as: type).entries.count == 3) }
  }

  @Test func shouldNeverLoseATextItGuessed() throws {
    try forAll(iterations: 2000) { generator in
      let pool = [
        "1", "1,5", "1.5", "3/9/2026", "25/12/2026", "12%", "$5", "Yes", "No", "x", "a@b.example", "https://a.example", "+1 555 123 4567", "a, b", "b", "", " ", "2026-03-09",
      ]
      let kinds = generator.shuffled(pool).prefix(generator.int(in: 1...3))
      let texts = (0..<generator.int(in: 0...9)).map { _ in generator.chance(0.02) ? generator.unicodeString(maxLength: 9) : generator.pick(from: Array(kinds)) }
      let reading = ColumnTypeGuesser.guess(texts)
      #expect(reading.entries.count == texts.count)
      #expect(reading.unreadableCount == 0, "\(texts)")
      for (text, entry) in zip(texts, reading.entries) { #expect((entry == .empty) == text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
    }
  }
}
