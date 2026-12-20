import AccrueCore
import Foundation
import ShadowAppShell
import ShadowCore
import ShadowStore
import Testing

@testable import Accrue

@MainActor
@Suite("Expense import", TestTimeLimit.standard)
struct ExpenseImportModelTests {
  private static let franc = CurrencyCode("CHF")!
  private static let expenses = AccrueUITestImportSource.json(today: TestClock.day0)

  private func withFile(_ contents: Data, _ body: (URL) async throws -> Void) async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "ExpenseImportModelTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appending(path: "accrue-expenses.json")
    try contents.write(to: url)
    try await body(url)
  }

  private func reviewing(_ context: AccrueScreenContext, _ json: String = expenses) async throws -> ExpenseImportModel {
    let model = ExpenseImportModel(context: context)
    try await withFile(Data(json.utf8)) { url in await model.picked(.success(url)) }
    try #require(model.stage == .reviewing)
    return model
  }

  private func file(_ expenses: String) -> String {
    #"{"format":"\#(ExpenseImportFormat.identifier)","version":\#(ExpenseImportFormat.version),"expenses":[\#(expenses)]}"#
  }

  private func budgets(_ context: AccrueScreenContext) async throws -> Set<CurrencyCode> {
    Set(try await context.store.read { transaction in try Budgets.live(in: transaction).currencies })
  }

  @Test("should load the instructions for an agent with the format, the owner's currencies and their categories")
  func loadsTheGuide() async throws {
    let model = ExpenseImportModel(context: try await MoneyFixture.context())
    #expect(model.guide == nil && model.stage == .start && !model.canImport)

    await model.loadGuide()

    let guide = try #require(model.guide)
    #expect(model.guideFailure == nil)
    for expected in [ExpenseImportFormat.identifier, "EUR", "NOK", "`groceries`", "2026-03-02"] { #expect(guide.contains(expected), "\(expected)") }
  }

  @Test("should review the UI test's file: totals per currency, the budget it needs and the expense it cannot read")
  func reviewsAFile() async throws {
    let context = try await MoneyFixture.context()
    let model = try await reviewing(context)

    let review = try #require(model.review)
    #expect(review.name == "accrue-expenses.json" && review.count == 3 && model.canImport)
    #expect(review.totals.map(\.currency) == [MoneyFixture.euro, Self.franc])
    #expect(review.totals.map(\.count) == [2, 1] && review.totals.map(\.totalMinor) == [4_898, 1_890])
    #expect(review.days == TestClock.day0...TestClock.day0)
    #expect(review.plan.currenciesNeedingBudget == [Self.franc] && review.choices.newBudgets == [Self.franc])
    #expect(review.waiting(for: Self.franc) == 1 && review.withoutBudget == 0 && review.uncategorized == 0 && review.inClosedPeriods == 0)
    #expect(review.plan.problems.map(\.position) == [4] && review.plan.problems.map(\.reason) == [.amount(.notAboveZero)])
    #expect(try await MoneyFixture.expenseEntries(context).isEmpty, "a review writes nothing")
  }

  @Test("should hand the UI test's picker the same file, dated today")
  func writesTheUITestsFile() async throws {
    defer { try? FileManager.default.removeItem(at: AccrueUITestImportSource.directory) }
    let url = try await AccrueUITestImportSource.file(for: try await MoneyFixture.context()).get()

    #expect(url.lastPathComponent == AccrueUITestImportSource.name)
    #expect(try String(contentsOf: url, encoding: .utf8) == Self.expenses)
  }

  @Test("should refuse a file that is not one to import, with words and the code, and go on with the next")
  func refusesOtherFiles() async throws {
    let context = try await MoneyFixture.context()
    let refused: [(contents: String, code: String)] = [
      ("not json", "accrue_import.not_json"),
      (#"{"expenses":[]}"#, "accrue_import.wrong_format"),
      (#"{"format":"\#(ExpenseImportFormat.identifier)","version":99,"expenses":[]}"#, "accrue_import.unsupported_version"),
      (file(""), "accrue_import.empty"),
      (file(Array(repeating: "{}", count: ExpenseImportFormat.maximumExpenses + 1).joined(separator: ",")), "accrue_import.too_many"),
    ]
    let model = ExpenseImportModel(context: context)
    var headlines = Set<String>()
    for (contents, code) in refused {
      try await withFile(Data(contents.utf8)) { url in await model.picked(.success(url)) }
      guard case .refused(let error) = model.stage else {
        Issue.record("\(code) was not refused")
        continue
      }
      #expect(error.detail == code && model.review == nil && !model.canImport)
      headlines.insert(error.headline)
    }
    #expect(headlines.count == refused.count, "each says what to do about it")

    try await withFile(Data(Self.expenses.utf8)) { url in await model.picked(.success(url)) }
    #expect(model.stage == .reviewing)
    model.startOver()
    #expect(model.stage == .start && model.review == nil)
  }

  @Test("should refuse a file past the size limit and one that is gone")
  func refusesOversizedAndMissingFiles() async throws {
    let model = ExpenseImportModel(context: try await MoneyFixture.context())

    try await withFile(Data(repeating: UInt8(ascii: " "), count: ExpenseImportFormat.maximumBytes + 1)) { url in await model.picked(.success(url)) }
    #expect(model.stage == .refused(ImportCopy.refusal(ExpenseImportError.tooLarge(maximumBytes: ExpenseImportFormat.maximumBytes))))

    await model.picked(.success(FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json")))
    guard case .refused(let error) = model.stage else {
      Issue.record("a missing file was not refused")
      return
    }
    #expect(error.detail == "accrue_import.unreadable")
  }

  @Test("should change nothing when the picker is cancelled")
  func ignoresACancelledPicker() async throws {
    let model = try await reviewing(try await MoneyFixture.context())
    let review = model.review

    await model.picked(.failure(CocoaError(.userCancelled)))

    #expect(model.stage == .reviewing && model.review == review)
  }

  @Test("should count again what the owner's choices import: a budget left out, and a possible duplicate let in")
  func followsTheChoices() async throws {
    let context = try await MoneyFixture.context()
    try await MoneyFixture.expense(context, 761, note: "Tram")
    let model = try await reviewing(context)
    #expect(model.review?.plan.count(.possibleDuplicate) == 1)
    #expect(model.review?.totals.map(\.totalMinor) == [4_137, 1_890], "a possible duplicate stays out until let in")

    model.review?.choices.includesPossibleDuplicates = true
    #expect(model.review?.totals.map(\.totalMinor) == [4_898, 1_890])
    model.review?.choices.newBudgets = []
    #expect(model.review?.totals.map(\.currency) == [MoneyFixture.euro] && model.review?.withoutBudget == 1)
    model.review?.choices.includesPossibleDuplicates = false
    #expect(model.review?.count == 1 && model.canImport)
  }

  @Test("should have nothing to import when every expense waits for a budget not started")
  func holdsWithoutABudget() async throws {
    let context = try await MoneyFixture.context(budgets: [])
    let model = try await reviewing(context)
    #expect(model.review?.plan.currenciesNeedingBudget == [MoneyFixture.euro, Self.franc])

    model.review?.choices.newBudgets = []

    #expect(model.review?.count == 0 && model.review?.days == nil && model.review?.withoutBudget == 3 && !model.canImport)
    await model.importExpenses()
    #expect(model.stage == .reviewing)
    #expect(try await MoneyFixture.expenseEntries(context).isEmpty)
  }

  @Test("should import the expenses and start the missing budget, then undo both")
  func importsAndUndoes() async throws {
    let context = try await MoneyFixture.context()
    let kept = try await MoneyFixture.expense(context, 2_000, note: "Mine")
    let model = try await reviewing(context)

    await model.importExpenses()

    guard case .done(let result) = model.stage else {
      Issue.record("the import did not finish: \(String(describing: model.failure))")
      return
    }
    #expect(result.expenses.count == 3 && result.budgets == [BudgetRecord.monthlyID(for: Self.franc)] && model.review == nil)
    #expect(ImportCopy.done(result) == "3 expenses imported. 1 budget added. Set its limit in Budgets.")
    #expect(try await budgets(context) == [MoneyFixture.euro, MoneyFixture.krone, Self.franc])
    let imported = try await MoneyFixture.liveExpenses(context).filter { $0.id != kept.id }
    #expect(Set(imported.map(\.id)) == Set(result.expenses))
    #expect(Set(imported.compactMap(\.merchant)) == ["Imported Market", "Imported Tram", "Imported Kiosk"])
    #expect(imported.first { $0.merchant == "Imported Market" }?.category == CategoryKey("groceries"))
    #expect(imported.first { $0.currency == Self.franc }?.category == MoneyFixture.uncategorised)

    await model.undo(result)

    #expect(model.stage == .undone && model.failure == nil)
    #expect(try await MoneyFixture.liveExpenses(context).map(\.id) == [kept.id])
    #expect(try await budgets(context) == [MoneyFixture.euro, MoneyFixture.krone])
  }

  @Test("should find the expenses of a file already imported, and bring them back after an undo")
  func importsAgain() async throws {
    let context = try await MoneyFixture.context()
    let model = try await reviewing(context)
    await model.importExpenses()
    guard case .done(let first) = model.stage else {
      Issue.record("the import did not finish")
      return
    }
    let again = try await reviewing(context)
    #expect(again.review?.plan.count(.alreadyImported) == 3 && !again.canImport)

    await model.undo(first)
    let restored = try await reviewing(context)
    #expect(restored.review?.plan.count(.deletedBefore) == 3)
    #expect(restored.review?.choices.includesDeleted == true && restored.review?.count == 3, "the file brings nothing else")
    await restored.importExpenses()

    guard case .done(let second) = restored.stage else {
      Issue.record("the second import did not finish: \(String(describing: restored.failure))")
      return
    }
    #expect(Set(second.expenses) == Set(first.expenses))
    #expect(Set(try await MoneyFixture.liveExpenses(context).map(\.id)) == Set(first.expenses))
    #expect(try await budgets(context).contains(Self.franc))
  }

  @Test("should have words for every reason an expense cannot be read and for the days a file covers")
  func describesProblems() throws {
    let good = #""date":"2026-03-01","amount":"5","currency":"EUR""#
    let expenses = [
      "7", #"{"amount":"5","currency":"EUR"}"#, #"{"date":"2026-03-01","amount":true,"currency":"EUR"}"#,
      "{\(good),\"note\":\"\(String(repeating: "n", count: ExpenseImportFormat.maximumNoteLength + 1))\"}", #"{"date":"yesterday","amount":"5","currency":"EUR"}"#,
      #"{"date":"2026-03-03","amount":"5","currency":"EUR"}"#, #"{"date":"1969-12-31","amount":"5","currency":"EUR"}"#,
      #"{"date":"2026-03-01","amount":"5","currency":"euros"}"#, #"{"date":"2026-03-01","amount":"0","currency":"EUR"}"#,
      #"{"date":"2026-03-01","amount":"-5","currency":"EUR"}"#, "{\(good),\"reference\":\"bank-1\"}", "{\(good),\"reference\":\"bank-1\"}",
    ]
    let read = try ExpenseImportFile.read(Data(file(expenses.joined(separator: ",")).utf8), today: TestClock.day0)
    #expect(read.rows.map(\.position) == [11] && read.problems.count == 11)

    let english = MoneyFixture.english
    let texts = read.problems.map { ImportCopy.problem($0, locale: english) }
    #expect(Set(texts).count == texts.count, "\(texts)")
    #expect(texts.contains("The date is missing.") && texts.contains("Mar 3, 2026 is in the future."))
    #expect(ImportCopy.days(TestClock.day0...TestClock.day0, locale: english) == "Mar 2, 2026")
    #expect(ImportCopy.days(TestClock.day0...TestClock.day(1), locale: english) == "Mar 2, 2026 to Mar 3, 2026")
  }
}
