import Foundation
import ShadowCore
import Testing

@testable import AccrueCore

@Suite("Expense import file", TestTimeLimit.quick)
struct ExpenseImportFileTests {
  private typealias I = ExpenseImportFixture

  private static func problem(_ expense: String) throws -> ExpenseImportProblem.Reason? {
    let file = try I.file(expense)
    #expect(file.rows.isEmpty)
    return file.problems.first?.reason
  }

  private static func refusal(_ text: String) -> ExpenseImportError? {
    refusal(Data(text.utf8))
  }

  private static func refusal(_ data: Data) -> ExpenseImportError? {
    do throws(ExpenseImportError) {
      _ = try ExpenseImportFile.read(data, today: I.today)
      return nil
    } catch {
      return error
    }
  }

  @Test func shouldReadEveryMemberOfAnExpense() throws {
    let file = try I.file(
      #"{"reference":"bank-1","date":"2026-11-03","amount":"42.50","currency":"EUR","category":"groceries","merchant":"Market Hall","note":"Weekly shop","extra":[1]}"#)
    let row = try #require(file.rows.first)
    #expect(file.rows.count == 1 && file.problems.isEmpty)
    #expect(row.position == 1 && row.date == MoneyReadsFixture.date("2026-11-03") && row.amountMinor == 4_250 && row.currency == I.eur)
    #expect(row.category == "groceries" && row.merchant == "Market Hall" && row.note == "Weekly shop")
  }

  @Test func shouldReadAmountsWrittenAsStringsOrNumbersInEachCurrencysPlaces() throws {
    let amounts: [(json: String, currency: String, minor: Int64)] = [
      (#""42.5""#, "EUR", 4_250), ("42.5", "EUR", 4_250), ("1249.99", "EUR", 124_999), ("0.1", "EUR", 10), ("12", "EUR", 1_200), ("1e2", "EUR", 10_000),
      ("1500", "JPY", 1_500), (#""1.234""#, "KWD", 1_234), ("4.35", "eur", 435), (#""9999999999.99""#, "EUR", 999_999_999_999),
    ]
    for amount in amounts {
      let file = try I.file(#"{"date":"2026-11-03","amount":\#(amount.json),"currency":"\#(amount.currency)"}"#)
      #expect(file.rows.first?.amountMinor == amount.minor, "\(amount.json) \(amount.currency): \(file.problems)")
      #expect(file.rows.first?.currency.code == amount.currency.uppercased())
    }
  }

  @Test func shouldNameWhatIsWrongWithEachExpense() throws {
    let long = String(repeating: "x", count: 201)
    let cases: [(String, ExpenseImportProblem.Reason)] = [
      ("7", .notAnObject), ("null", .notAnObject), ("[]", .notAnObject), ("{}", .missing(.date)),
      (#"{"date":"2026-11-03","currency":"EUR"}"#, .missing(.amount)), (#"{"date":"2026-11-03","amount":null,"currency":"EUR"}"#, .missing(.amount)),
      (#"{"date":"2026-11-03","amount":"1"}"#, .missing(.currency)), (#"{"date":"2026-11-03","amount":"1","currency":" "}"#, .missing(.currency)),
      (#"{"date":20261103,"amount":"1","currency":"EUR"}"#, .wrongType(.date)), (#"{"date":"2026-11-03","amount":true,"currency":"EUR"}"#, .wrongType(.amount)),
      (#"{"date":"2026-11-03","amount":{"minor":1},"currency":"EUR"}"#, .wrongType(.amount)),
      (#"{"date":"2026-11-03","amount":"1","currency":"EUR","merchant":["A"]}"#, .wrongType(.merchant)),
      (I.row("03/11/2026"), .invalidDate("03/11/2026")), (I.row("2026-02-30"), .invalidDate("2026-02-30")),
      (I.row("2026-11-22"), .dateInFuture(MoneyReadsFixture.date("2026-11-22"))), (I.row("1969-12-31"), .dateTooEarly(MoneyReadsFixture.date("1969-12-31"))),
      (I.row("2026-11-03", "1", "Euro"), .unknownCurrency("Euro")), (I.row("2026-11-03", "1", "ZZZ"), .unknownCurrency("ZZZ")),
      (I.row("2026-11-03", "0"), .amount(.notAboveZero)), (I.row("2026-11-03", "-5"), .amount(.negative)),
      (I.row("2026-11-03", "1.234"), .amount(.tooPrecise(allowedPlaces: 2))), (I.row("2026-11-03", "1.5", "JPY"), .amount(.tooPrecise(allowedPlaces: 0))),
      (I.row("2026-11-03", "1,249.50"), .amount(.unexpectedCharacter(","))), (I.row("2026-11-03", "10000000000"), .amount(.aboveMaximum(maximumMinor: 999_999_999_999))),
      (I.row(merchant: long), .tooLong(.merchant, maximum: 200)), (I.row(category: long), .tooLong(.category, maximum: 200)),
      (I.row(reference: long), .tooLong(.reference, maximum: 200)),
      (#"{"date":"2026-11-03","amount":"1","currency":"EUR","note":"\#(String(repeating: "x", count: 1_001))"}"#, .tooLong(.note, maximum: 1_000)),
    ]
    for (expense, reason) in cases { #expect(try Self.problem(expense) == reason, "\(expense.prefix(90))") }
  }

  @Test func shouldReadTheGoodExpensesBesideTheBadOnes() throws {
    let file = try I.file(I.row(merchant: "A"), "7", I.row("2026-11-04", "x"), I.row("2026-11-05", merchant: "B"))
    #expect(file.rows.map(\.position) == [1, 4] && file.rows.map(\.merchant) == ["A", "B"])
    #expect(file.problems.map(\.position) == [2, 3])
  }

  @Test func shouldAcceptTheFirstAndLastDaysAndTheLongestTexts() throws {
    let longest = String(repeating: "x", count: 200)
    let file = try I.file(I.row("1970-01-01"), I.row("2026-11-21"), I.row(merchant: longest))
    #expect(file.problems.isEmpty && file.rows.last?.merchant == longest)
  }

  @Test func shouldRefuseAWholeFileItCannotRead() {
    #expect(Self.refusal("not json") == .notJSON)
    #expect(Self.refusal("") == .notJSON)
    #expect(Self.refusal("[]") == .wrongFormat)
    #expect(Self.refusal("7") == .wrongFormat)
    #expect(Self.refusal(#"{"version":1,"expenses":[]}"#) == .wrongFormat)
    #expect(Self.refusal(#"{"format":"com.example.other","version":1,"expenses":[{}]}"#) == .wrongFormat)
    #expect(Self.refusal(#"{"format":"com.shadow.apps.accrue.expenses","version":1}"#) == .wrongFormat)
    #expect(Self.refusal(#"{"format":"com.shadow.apps.accrue.expenses","version":1,"expenses":{}}"#) == .wrongFormat)
    #expect(Self.refusal(#"{"format":"com.shadow.apps.accrue.expenses","version":2,"expenses":"later"}"#) == .unsupportedVersion(2))
    #expect(Self.refusal(#"{"format":"com.shadow.apps.accrue.expenses","version":"1","expenses":[]}"#) == .unsupportedVersion(nil))
    #expect(Self.refusal(I.data()) == .empty)
  }

  @Test func shouldHoldAFileToItsLimits() throws {
    #expect(Self.refusal(Data(repeating: 0x20, count: ExpenseImportFormat.maximumBytes + 1)) == .tooLarge(maximumBytes: ExpenseImportFormat.maximumBytes))
    let maximum = ExpenseImportFormat.maximumExpenses
    #expect(Self.refusal(I.data(Array(repeating: "{}", count: maximum + 1).joined(separator: ","))) == .tooMany(count: maximum + 1, maximum: maximum))
    #expect(try ExpenseImportFile.read(I.data(Array(repeating: "{}", count: maximum).joined(separator: ",")), today: I.today).problems.count == maximum)
  }

  @Test func shouldReadAFileThatStartsWithAByteOrderMark() throws {
    let file = try ExpenseImportFile.read(Data([0xEF, 0xBB, 0xBF]) + I.data(I.row()), today: I.today)
    #expect(file.rows.count == 1)
  }

  @Test func shouldCleanTextOfHiddenCharactersAndKeepLinesOnlyInANote() throws {
    let file = try I.file(
      #"{"date":" 2026-11-03 ","amount":"1","currency":"eur","merchant":"  Ma\u0000rket\u202E\nHall\u200B ","note":" One\r\nTwo\tthree\u0007 ","category":"\u200B"}"#,
      #"{"date":"2026-11-03","amount":"1","currency":"EUR","merchant":"👩\u200D🍳"}"#)
    let row = try #require(file.rows.first)
    #expect(row.merchant == "Market Hall")
    #expect(row.note == "One\nTwo three")
    #expect(row.category == nil, "nothing visible is nothing")
    #expect(file.rows.last?.merchant == "👩\u{200D}🍳", "a joiner holds an emoji together")
  }

  @Test func shouldKnowAnExpenseByItsReferenceElseByWhatItIs() throws {
    let referenced = try I.file(I.row(reference: "a"), I.row("2026-11-09", "1", merchant: "Moved", reference: "a"), I.row("2026-11-03", "42.50", "USD", reference: "a"))
    #expect(referenced.rows.map(\.position) == [1, 3], "one reference in two currencies names two expenses")
    #expect(referenced.problems == [ExpenseImportProblem(position: 2, reason: .repeatedReference("a"))])
    let corrected = try I.file(I.row("2026-11-04", "40", merchant: "Corrected", reference: "a"))
    #expect(corrected.rows.first?.id == referenced.rows.first?.id)

    let first = try I.file(I.row(merchant: "Bus"), I.row(merchant: "Bus"), I.row(merchant: "Train"))
    #expect(Set(first.rows.map(\.id)).count == 3, "two rides alike are two expenses")
    let second = try I.file(I.row(merchant: "Train"), I.row(merchant: "Bus", category: "transport"))
    #expect(second.rows.map(\.id) == [first.rows[2].id, first.rows[0].id], "whatever the order, and whatever the category says")
  }
}
