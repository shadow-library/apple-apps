import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

@Suite("Expense importer", TestTimeLimit.standard)
struct ExpenseImporterTests {
  private typealias I = ExpenseImportFixture

  @Test func shouldSayWhatEachExpenseIsAgainstTheVault() async throws {
    let file = try I.file(
      I.row(merchant: "Imported"), I.row("2026-11-04", merchant: "Deleted"), I.row("2026-11-05", "8.00", merchant: "Logged by hand"),
      I.row("2026-11-05", "8.00", merchant: "Second"), I.row("2026-11-06", merchant: "New"))
    let store = try await I.store([MoneyReadsFixture.main(), MoneyReadsFixture.expense(1, 800, "EUR", on: "2026-11-05")])
    let earlier = try await I.apply(try I.file(I.row(merchant: "Imported"), I.row("2026-11-04", merchant: "Deleted")), in: store)
    try await MoneyReadsFixture.write(store) { transaction in try ExpenseEdits.delete(earlier.expenses[1], in: &transaction) }

    let plan = try await ExpenseImporter.plan(file, in: store)
    #expect(plan.items.map(\.status) == [.alreadyImported, .deletedBefore, .possibleDuplicate, .new, .new], "one expense there answers for one in the file")
    #expect(plan.count(.new) == 2 && plan.count(.possibleDuplicate) == 1)
    #expect(plan.items.allSatisfy { !$0.needsBudget && !$0.isInClosedPeriod } && plan.currenciesNeedingBudget.isEmpty)
    #expect(plan.selected(plan.suggestedChoices).map(\.row.position) == [4, 5])
    #expect(plan.selected(ExpenseImportChoices(includesPossibleDuplicates: true)).map(\.row.position) == [3, 4, 5])
    #expect(plan.selected(ExpenseImportChoices(includesDeleted: true)).map(\.row.position) == [2, 4, 5])
  }

  @Test func shouldNeverTakeAnExpenseOfTheSameFileForADuplicateOfAnother() async throws {
    let store = try await I.store()
    try await I.apply(try I.file(I.row(merchant: "Bus")), in: store)
    let plan = try await ExpenseImporter.plan(try I.file(I.row(merchant: "Bus"), I.row(merchant: "Bus")), in: store)
    #expect(plan.items.map(\.status) == [.alreadyImported, .new], "the second ride is not the first one, already imported")
  }

  @Test func shouldMatchCategoriesByKeyOrLabelAndMarkUnknownOnes() async throws {
    let store = try await I.store([MoneyReadsFixture.main(), ExpenseCategoryRecord(key: MoneyReadsFixture.category("pets"), label: "Cat things")])
    let file = try I.file(
      I.row(category: "Groceries"), I.row("2026-11-04", category: "cat THINGS"), I.row("2026-11-05", category: "pets"),
      I.row("2026-11-06", category: "yachts"), I.row("2026-11-07"))
    let plan = try await ExpenseImporter.plan(file, in: store)
    #expect(plan.items.map(\.category.key) == ["groceries", "pets", "pets", "uncat", "uncat"])
    #expect(plan.items.map(\.hasUnknownCategory) == [false, false, false, true, false], "no category is not an unknown one")
  }

  @Test func shouldImportEverythingAnExpenseCarries() async throws {
    let store = try await I.store()
    let file = try I.file(#"{"date":"2026-11-03","amount":"42.50","currency":"EUR","category":"groceries","merchant":"Market Hall","note":"Weekly\nshop"}"#)
    let result = try await I.apply(file, in: store)
    let expected = ExpenseRecord(
      id: file.rows[0].id, amountMinor: 4_250, currency: I.eur, occurredOn: MoneyReadsFixture.date("2026-11-03"), category: MoneyReadsFixture.category("groceries"),
      merchant: "Market Hall", note: "Weekly\nshop", loggedAtMillis: I.moment.instantMillis, loggedZone: "Europe/Oslo")
    #expect(try await I.expenses(in: store) == [expected])
    #expect(result == ExpenseImportResult(expenses: [expected.id], budgets: []))
  }

  @Test func shouldImportNothingTwice() async throws {
    let store = try await I.store()
    let file = try I.file(I.row(reference: "a"), I.row("2026-11-04"), I.row("2026-11-04"))
    #expect(try await I.apply(file, in: store).expenses.count == 3)
    let before = try await store.pendingChanges(limit: .max).count
    let plan = try await ExpenseImporter.plan(file, in: store)
    #expect(plan.items.allSatisfy { $0.status == .alreadyImported })
    let everything = ExpenseImportChoices(includesPossibleDuplicates: true, includesDeleted: true)
    #expect(try await I.apply(file, everything, in: store) == ExpenseImportResult(expenses: [], budgets: []))
    #expect(try await store.pendingChanges(limit: .max).count == before)
  }

  @Test func shouldStartOnlyTheBudgetsTheOwnerChoseAndLeaveTheOtherCurrenciesOut() async throws {
    let store = try await I.store()
    let file = try I.file(I.row("2026-11-03", "1", "USD"), I.row("2026-11-03", "2", "GBP"), I.row("2026-11-03", "3"), I.row("2026-11-04", "4", "USD"))
    let plan = try await ExpenseImporter.plan(file, in: store)
    #expect(plan.currenciesNeedingBudget == [I.usd, I.gbp], "in the order the file first needs them")
    #expect(plan.items.map(\.needsBudget) == [true, true, false, true])
    #expect(plan.suggestedChoices == ExpenseImportChoices(newBudgets: [I.usd, I.gbp]))

    let result = try await I.apply(file, ExpenseImportChoices(newBudgets: [I.usd]), in: store)
    #expect(result.budgets == [BudgetRecord.monthlyID(for: I.usd)] && result.expenses.count == 3)
    let budgets = try await I.budgets(in: store)
    #expect(budgets.currencies == [I.eur, I.usd])
    #expect(budgets.monthly(in: I.usd)?.record == BudgetRecord(id: result.budgets[0], currency: I.usd, period: .monthly, createdOn: I.today))
    let left = try await ExpenseImporter.plan(file, in: store)
    #expect(left.items.map(\.status) == [.alreadyImported, .new, .alreadyImported, .alreadyImported])
  }

  @Test func shouldStartNoBudgetNothingSelectedNeeds() async throws {
    let store = try await I.store()
    let result = try await I.apply(try I.file(I.row()), ExpenseImportChoices(newBudgets: [I.usd]), in: store)
    #expect(result.budgets.isEmpty)
    #expect(try await I.budgets(in: store).currencies == [I.eur])
  }

  @Test func shouldNeedABudgetOnlyForDaysATripDoesNotCover() async throws {
    let store = try await I.store([MoneyReadsFixture.main(), BudgetStandingsFixture.trip(1, I.usd, limitMinor: 50_000, from: "2026-11-02", through: "2026-11-05")])
    let plan = try await ExpenseImporter.plan(try I.file(I.row("2026-11-03", "1", "USD"), I.row("2026-11-09", "1", "USD")), in: store)
    #expect(plan.items.map(\.needsBudget) == [false, true])
  }

  @Test func shouldWriteNothingWhenAnyPartOfTheImportFails() async throws {
    struct Stop: Error {}
    let store = try await I.store()
    let file = try I.file(I.row("2026-11-03", "1", "USD"), I.row())
    await #expect(throws: (any Error).self) {
      try await store.write { transaction in
        _ = try ExpenseImporter.apply(file, choices: ExpenseImportChoices(newBudgets: [I.usd]), zone: nil, at: I.moment, in: &transaction)
        throw Stop()
      }
    }
    #expect(try await I.expenses(in: store).isEmpty)
    #expect(try await I.budgets(in: store).currencies == [I.eur])
  }

  @Test func shouldBringBackDeletedExpensesWhenTheOwnerAsksOrTheFileHasNothingElse() async throws {
    let store = try await I.store()
    let file = try I.file(I.row(merchant: "Market Hall"))
    let first = try await I.apply(file, in: store)
    try await I.undo(first, in: store)
    let plan = try await ExpenseImporter.plan(file, in: store)
    #expect(plan.items.map(\.status) == [.deletedBefore] && plan.suggestedChoices.includesDeleted)
    #expect(try await I.apply(file, in: store).expenses.isEmpty, "never without being asked")
    #expect(try await I.apply(file, plan.suggestedChoices, in: store) == first)
    #expect(try await I.expenses(in: store).map(\.merchant) == ["Market Hall"])

    let longer = try await ExpenseImporter.plan(try I.file(I.row("2026-11-09")), in: store)
    #expect(!longer.suggestedChoices.includesDeleted)
  }

  @Test func shouldMarkAnExpenseInAClosedPeriodAndLeaveItsCloseAsItWas() async throws {
    let october = SavingsFixture.deposit("2026-10", 5_000)
    let store = try await I.store([MoneyReadsFixture.main(limitMinor: 100_000), october])
    let file = try I.file(I.row("2026-10-31"), I.row("2026-11-01"))
    let plan = try await ExpenseImporter.plan(file, in: store)
    #expect(plan.items.map(\.isInClosedPeriod) == [true, false])
    #expect(try await I.apply(file, in: store).expenses.count == 2)
    let closes = try await store.read { transaction in try BudgetBook.load(from: transaction) }.closes
    #expect(closes == [october.closeKey: october.close])
  }

  @Test func shouldShowAnImportedPastInTheBudgetsMonths() async throws {
    let store = try await I.store([])
    let file = try I.file(I.row("2026-08-10", "40"), I.row("2026-10-02", "7"))
    let plan = try await ExpenseImporter.plan(file, in: store)
    try await I.apply(file, plan.suggestedChoices, in: store)
    let trend = try #require(try await MoneyReads.trend(of: nil, in: store, today: I.today))
    #expect(trend.months.map(\.spentMinor) == [4_000, 0, 700, 0], "from August, though the budget started today")
  }

  @Test func shouldUndoAnImportAndTheBudgetsItStarted() async throws {
    let store = try await I.store([MoneyReadsFixture.main(), MoneyReadsFixture.expense(1, 800, "EUR", on: "2026-11-05")])
    let file = try I.file(I.row(), I.row("2026-11-03", "1", "USD"), I.row("2026-11-03", "1", "GBP"))
    let result = try await I.apply(file, ExpenseImportChoices(newBudgets: [I.usd, I.gbp]), in: store)
    try await I.undo(result, in: store)
    #expect(try await I.expenses(in: store).map(\.id) == [MoneyReadsFixture.id(1)])
    #expect(try await I.budgets(in: store).currencies == [I.eur])
    try await I.undo(result, in: store)
    #expect(try await I.expenses(in: store).count == 1, "undoing twice changes nothing more")

    let plan = try await ExpenseImporter.plan(file, in: store)
    let again = try await I.apply(file, plan.suggestedChoices, in: store)
    #expect(again.expenses == result.expenses && again.budgets.count == 2)
    #expect(Set(again.budgets).isDisjoint(with: result.budgets), "a deleted budget keeps its own id")
  }

  @Test func shouldKeepAStartedBudgetTheOwnerUsesOrSetUpSince() async throws {
    let store = try await I.store()
    let jpy = MoneyReadsFixture.currency("JPY")
    let chf = MoneyReadsFixture.currency("CHF")
    let file = try I.file(
      I.row("2026-11-03", "1", "USD"), I.row("2026-11-03", "1", "GBP"), I.row("2026-11-03", "1", "JPY"), I.row("2026-11-03", "1", "CHF"), I.row("2026-11-03", "1", "SEK"))
    let result = try await I.apply(file, try await ExpenseImporter.plan(file, in: store).suggestedChoices, in: store)
    try await MoneyReadsFixture.write(store) { transaction in
      _ = try BudgetEdits.update(BudgetRecord.monthlyID(for: I.usd), today: I.today, in: &transaction) { $0.limitMinor = 10_000 }
      _ = try BudgetEdits.update(BudgetRecord.monthlyID(for: jpy), today: I.today, in: &transaction) { $0.name = "Japan" }
      try ExpenseEdits.create(MoneyReadsFixture.expense(9, 100, "GBP", on: "2026-11-20"), today: I.today, in: &transaction)
      try GoalEdits.create(
        GoalDraft(name: "Skis", symbol: "snowflake", targetMinor: 100, currency: chf), id: SavingsFixture.goalID(1), today: I.today, in: &transaction)
    }
    try await I.undo(result, in: store)
    #expect(Set(try await I.budgets(in: store).currencies) == [I.eur, I.usd, I.gbp, jpy, chf], "only the krona budget goes")
    #expect(try await I.expenses(in: store).map(\.id) == [MoneyReadsFixture.id(9)])
  }

  @Test func shouldSettleTheSameImportOnTwoDevicesOnOneSetOfExpenses() async throws {
    let clock = AccrueTestClock()
    let stores = [try AccrueStore.openInMemory(wallClock: clock.function), try AccrueStore.openInMemory(wallClock: clock.function)]
    let file = try I.file(I.row(), I.row("2026-11-03", "1", "USD"))
    for store in stores {
      let plan = try await ExpenseImporter.plan(file, in: store)
      try await I.apply(file, plan.suggestedChoices, in: store)
      clock.advance()
    }
    try await AccrueStoreFixture.exchange(stores[0], stores[1])
    for store in stores {
      #expect(Set(try await I.expenses(in: store).map(\.id)) == Set(file.rows.map(\.id)))
      #expect(try await I.budgets(in: store).live.count == 2)
    }
  }

  @Test func shouldImportTheLargestFileInReasonableTime() async throws {
    let count = ExpenseImportFormat.maximumExpenses
    let rows = try (0..<count).map { index in
      let date = try #require(I.today.adding(days: -(index % 1_000)))
      return I.row(date.isoString, "\(index % 90 + 1).25", index.isMultiple(of: 5) ? "USD" : "EUR", merchant: "Shop \(index)", reference: "r\(index)")
    }
    let store = try await I.store()
    let clock = ContinuousClock()
    let started = clock.now
    let file = try ExpenseImportFile.read(I.data(rows.joined(separator: ",")), today: I.today)
    let plan = try await ExpenseImporter.plan(file, in: store)
    let result = try await I.apply(file, plan.suggestedChoices, in: store)
    let elapsed = clock.now - started
    #expect(result.expenses.count == count)
    #expect(try await I.expenses(in: store).count == count)
    #expect(elapsed < .seconds(60), "read, planned and applied in \(elapsed)")
  }
}
