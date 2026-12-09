import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import MemoirCore

@Suite("Expense preset edits", TestTimeLimit.standard)
struct ExpensePresetEditsTests {
  private typealias P = ExpensePresetFixture

  private static func stores(_ records: [any MemoirRecord] = []) async throws -> MemoirStores {
    let stores = try MemoirStores.openInMemory()
    try await MoneyReadsFixture.seed(stores.main, [MoneyReadsFixture.settings()] + records)
    return stores
  }

  @discardableResult
  private static func create(_ number: Int, _ draft: ExpensePresetDraft = P.draft(), in stores: MemoirStores) async throws -> ExpensePresetRecord {
    try await stores.main.write { transaction in try ExpensePresetEdits.create(draft, id: P.id(number), in: &transaction) }
  }

  private static func order(_ stores: MemoirStores) async throws -> [UUID] {
    try await P.live(in: stores.main).map(\.id)
  }

  @Test func shouldCreateAPresetAfterTheLastLiveOneIgnoringRemovedRanks() async throws {
    let stores = try await Self.stores([P.preset(1, rank: "V"), P.preset(2, rank: "z")])
    try await P.remove(2, in: stores.main)
    let created = try await Self.create(3, P.draft("  Milk  ", merchant: "  "), in: stores)
    #expect(created.name == "Milk" && created.merchant == nil && created.unitMinor == 650 && created.currency == MoneyReadsFixture.currency("EUR"))
    #expect(created.rank == ListRank.between(ListRank("V"), nil), "the removed preset's rank is not a neighbour")
    let next = try await Self.create(4, P.draft("Shawarma", unitMinor: 1_200, merchant: " Corner ", tap: .asksQuantity), in: stores)
    #expect(next.merchant == "Corner" && next.tap == .known(.asksQuantity) && created.rank < next.rank)
    #expect(try await Self.order(stores) == [P.id(1), P.id(3), P.id(4)])
  }

  @Test func shouldRefuseAPresetWithoutItsDetails() async throws {
    let stores = try await Self.stores()
    let maximum = try AmountInput.maximumMinorUnits(of: MoneyReadsFixture.currency("EUR"))
    let cases: [(ExpensePresetDraft, FinanceError)] = [
      (P.draft(" \n "), .presetNameRequired), (P.draft(unitMinor: 0), .amountNotPositive(0)), (P.draft(unitMinor: -5), .amountNotPositive(-5)),
      (P.draft(unitMinor: maximum + 1), .amountAboveMaximum(maximumMinor: maximum)),
    ]
    for (draft, expected) in cases {
      #expect(await P.refusal(in: stores.main) { transaction in try ExpensePresetEdits.create(draft, id: P.id(1), in: &transaction) } == expected)
    }
    #expect(try await P.live(in: stores.main).isEmpty, "refusals write nothing")
  }

  @Test func shouldRefuseAnIdAlreadyHeldEvenByARemovedPreset() async throws {
    let stores = try await Self.stores()
    try await Self.create(1, in: stores)
    #expect(await P.refusal(in: stores.main) { transaction in try ExpensePresetEdits.create(P.draft(), id: P.id(1), in: &transaction) } == .presetExists(P.id(1)))
    try await stores.main.write { transaction in try ExpensePresetEdits.delete(P.id(1), in: &transaction) }
    #expect(await P.refusal(in: stores.main) { transaction in try ExpensePresetEdits.create(P.draft(), id: P.id(1), in: &transaction) } == .presetExists(P.id(1)))
  }

  @Test func shouldSpreadEveryRankWhenNoneFitsAfterTheLast() async throws {
    let stores = try await Self.stores([P.preset(1, rank: "V"), P.preset(2, rank: String(repeating: "z", count: ListRank.maximumLength))])
    try await Self.create(3, in: stores)
    let live = try await P.live(in: stores.main)
    #expect(live.map(\.id) == [P.id(1), P.id(2), P.id(3)])
    #expect(live.map(\.rank.text) == ["F", "V", "k"])
  }

  @Test func shouldKeepAtMostAsManyPresetsAsOneDigitRanksHold() async throws {
    let ranks = try #require(ListRank.spread(ExpensePresetEdits.maximumPresets))
    let stores = try await Self.stores(ranks.enumerated().map { index, rank in P.preset(index + 1, rank: rank.text) })
    let refused = await P.refusal(in: stores.main) { transaction in try ExpensePresetEdits.create(P.draft(), id: P.id(100), in: &transaction) }
    #expect(refused == .presetLimitReached(maximum: 61))
    try await P.remove(1, in: stores.main)
    try await Self.create(100, in: stores)
  }

  @Test func shouldEditAPresetButKeepItsCurrency() async throws {
    let stores = try await Self.stores()
    let created = try await Self.create(1, in: stores)
    let edited = try await stores.main.write { transaction in
      try ExpensePresetEdits.update(P.id(1), in: &transaction) { draft in
        draft.name = " Oat milk "
        draft.unitMinor = 700
        draft.merchant = "Corner"
        draft.tap = .known(.asksQuantity)
      }
    }
    #expect(edited?.name == "Oat milk" && edited?.unitMinor == 700 && edited?.merchant == "Corner" && edited?.tap == .known(.asksQuantity))
    #expect(edited?.rank == created.rank)
    #expect(try await P.live(in: stores.main) == [try #require(edited)])

    let unchanged = try await stores.main.write { transaction in try ExpensePresetEdits.update(P.id(1), in: &transaction) { $0.name = "Oat milk  " } }
    #expect(unchanged == nil, "a change that trims to the stored value writes nothing")
    let currency = await P.refusal(in: stores.main) { transaction in
      try ExpensePresetEdits.update(P.id(1), in: &transaction) { $0.currency = MoneyReadsFixture.currency("USD") }
    }
    #expect(currency == .presetFieldFixed("currency"))
    #expect(await P.refusal(in: stores.main) { transaction in try ExpensePresetEdits.update(P.id(1), in: &transaction) { $0.unitMinor = 0 } } == .amountNotPositive(0))
    #expect(await P.refusal(in: stores.main) { transaction in try ExpensePresetEdits.update(P.id(9), in: &transaction) { $0.name = "Gone" } } == .presetAbsent(P.id(9)))
  }

  @Test func shouldReorderByRewritingOnlyTheMovedPresetsRank() async throws {
    let stores = try await Self.stores([P.preset(1, rank: "F"), P.preset(2, rank: "V"), P.preset(3, rank: "k"), P.preset(4, rank: "N")])
    try await P.remove(4, in: stores.main)
    let moved = try await stores.main.write { transaction in try ExpensePresetEdits.reorder(P.id(3), toIndex: 0, in: &transaction) }
    #expect(try #require(moved).rank < (try #require(ListRank("F"))))
    let live = try await P.live(in: stores.main)
    #expect(live.map(\.id) == [P.id(3), P.id(1), P.id(2)])
    #expect(live.first { $0.id == P.id(1) }?.rank.text == "F" && live.first { $0.id == P.id(2) }?.rank.text == "V")

    let same = try await stores.main.write { transaction in try ExpensePresetEdits.reorder(P.id(1), toIndex: 1, in: &transaction) }
    #expect(same == nil, "a preset already at its place is not written")
    let between = try await stores.main.write { transaction in try ExpensePresetEdits.reorder(P.id(3), toIndex: 1, in: &transaction) }
    let rank = try #require(between).rank
    #expect(try rank > #require(ListRank("F")) && rank < #require(ListRank("V")))
    #expect(try await Self.order(stores) == [P.id(1), P.id(3), P.id(2)], "the removed preset ranked between them is no neighbour")
    let last = try await stores.main.write { transaction in try ExpensePresetEdits.reorder(P.id(1), toIndex: 9, in: &transaction) }
    #expect(try #require(last).rank > (try #require(ListRank("V"))), "an index past the end moves the preset last")
    #expect(await P.refusal(in: stores.main) { transaction in try ExpensePresetEdits.reorder(P.id(4), toIndex: 0, in: &transaction) } == .presetAbsent(P.id(4)))
  }

  @Test func shouldSpreadEveryRankWhenNoneFitsBetweenTwoPresetsOfTheSameRank() async throws {
    let stores = try await Self.stores([P.preset(1, rank: "V"), P.preset(2, rank: "V"), P.preset(3, rank: "k")])
    _ = try await stores.main.write { transaction in try ExpensePresetEdits.reorder(P.id(3), toIndex: 1, in: &transaction) }
    let live = try await P.live(in: stores.main)
    #expect(live.map(\.id) == [P.id(1), P.id(3), P.id(2)])
    #expect(live.map(\.rank.text) == ["F", "V", "k"])
  }

  @Test func shouldPlaceAPresetAfterItsNeighbour() async throws {
    let stores = try await Self.stores([P.preset(1, rank: "F"), P.preset(2, rank: "V"), P.preset(3, rank: "k"), P.preset(4, rank: "q")])
    try await P.remove(4, in: stores.main)
    _ = try await stores.main.write { transaction in try ExpensePresetEdits.reorder(P.id(1), after: P.id(3), in: &transaction) }
    #expect(try await Self.order(stores) == [P.id(2), P.id(3), P.id(1)])
    _ = try await stores.main.write { transaction in try ExpensePresetEdits.reorder(P.id(1), after: nil, in: &transaction) }
    #expect(try await Self.order(stores) == [P.id(1), P.id(2), P.id(3)])
    #expect(
      await P.refusal(in: stores.main) { transaction in try ExpensePresetEdits.reorder(P.id(1), after: P.id(4), in: &transaction) } == .presetAbsent(P.id(4)),
      "a removed preset is no neighbour")
    #expect(
      await P.refusal(in: stores.main) { transaction in try ExpensePresetEdits.reorder(P.id(1), after: P.id(1), in: &transaction) } == .presetAbsent(P.id(1)),
      "a preset is never its own neighbour")
  }

  @Test func shouldHideADeletedPresetFromReads() async throws {
    let stores = try await Self.stores([P.preset(1, rank: "F"), P.preset(2, rank: "V")])
    try await stores.main.write { transaction in try ExpensePresetEdits.delete(P.id(1), in: &transaction) }
    #expect(try await ExpensePresetReads.load(in: stores).map(\.id) == [P.id(2)])
    #expect(await P.refusal(in: stores.main) { transaction in try ExpensePresetEdits.delete(P.id(1), in: &transaction) } == .presetAbsent(P.id(1)))
    #expect(await P.refusal(in: stores.main) { transaction in try ExpensePresetEdits.delete(P.id(9), in: &transaction) } == .presetAbsent(P.id(9)))
  }
}

@Suite("Expense preset log", TestTimeLimit.standard)
struct ExpensePresetLogTests {
  private typealias P = ExpensePresetFixture

  private static let deviceDay = MoneyReadsFixture.date("2026-11-22")
  private static let loggedAt = MoneyReadsFixture.millis(MoneyReadsFixture.date("2026-11-21"), hour: 21)
  private static let expenseID = MoneyReadsFixture.id(1)

  private static func stores(_ records: [any MemoirRecord]) async throws -> MemoirStores {
    let stores = try MemoirStores.openInMemory()
    try await MoneyReadsFixture.seed(stores.main, [MoneyReadsFixture.settings(), SavingsFixture.home()] + records)
    return stores
  }

  private static func log(_ number: Int, quantity: Int, in stores: MemoirStores) async throws -> (command: MemoirCommand, expense: ExpenseRecord) {
    let quantity = try ExpensePresetQuantity(quantity)
    return try await stores.main.write { transaction in
      try ExpensePresetLog.log(
        P.id(number), quantity: quantity, id: expenseID, on: deviceDay, loggedAtMillis: loggedAt, zone: "Asia/Dubai",
        note: { preset in quantity.value > 1 ? "\(quantity.value) × \(preset.name)" : preset.name }, issuer: MoneyReadsFixture.issuer(on: SavingsFixture.today),
        in: &transaction)
    }
  }

  private static func expense(from preset: ExpensePresetRecord, quantity: Int, note: String? = "Milk") throws -> ExpenseRecord {
    try ExpensePresetLog.expense(
      from: preset, quantity: try ExpensePresetQuantity(quantity), id: expenseID, on: deviceDay, loggedAtMillis: loggedAt, zone: "UTC", note: note)
  }

  private static func refusal(_ body: () throws -> Void) -> FinanceError? {
    do {
      try body()
      return nil
    } catch {
      return error as? FinanceError ?? .store("unexpected \(error)")
    }
  }

  @Test func shouldTakeAWholeQuantityFromOneToNinetyNine() {
    #expect(Self.refusal { _ = try ExpensePresetQuantity(0) } == .quantityOutOfRange(0))
    #expect(Self.refusal { _ = try ExpensePresetQuantity(-1) } == .quantityOutOfRange(-1))
    #expect(Self.refusal { _ = try ExpensePresetQuantity(100) } == .quantityOutOfRange(100))
    #expect((try? ExpensePresetQuantity(1))?.value == 1)
    #expect((try? ExpensePresetQuantity(99))?.value == 99)
    #expect(ExpensePresetQuantity.one.value == 1)
  }

  @Test func shouldMultiplyTheUnitInTheCurrencysOwnMinorUnits() throws {
    #expect(try Self.expense(from: P.preset(1, rank: "V", currency: "KWD", unitMinor: 1_250), quantity: 3).amountMinor == 3_750)
    #expect(try Self.expense(from: P.preset(1, rank: "V", currency: "JPY", unitMinor: 500), quantity: 99).amountMinor == 49_500)
    #expect(try Self.expense(from: P.preset(1, rank: "V"), quantity: 1, note: "  ").note == nil, "a blank note is no note")
  }

  @Test func shouldRefuseATotalAboveTheMaximumOrPastSixtyFourBits() throws {
    let eur = MoneyReadsFixture.currency("EUR")
    let maximum = try AmountInput.maximumMinorUnits(of: eur)
    let above = Self.refusal { _ = try Self.expense(from: P.preset(1, rank: "V", unitMinor: maximum / 2 + 1), quantity: 2) }
    #expect(above == .amountAboveMaximum(maximumMinor: maximum))
    let overflowing = Self.refusal { _ = try Self.expense(from: P.preset(1, rank: "V", unitMinor: Int64.max / 2), quantity: 3) }
    #expect(overflowing == .amountAboveMaximum(maximumMinor: maximum))
  }

  @Test func shouldLogTheUnitTimesTheQuantityWithThePresetsDetailsAndNothingElse() async throws {
    let stores = try await Self.stores([P.preset(1, rank: "V", category: "groceries", unitMinor: 1_200, merchant: "Corner", tap: .asksQuantity)])
    let logged = try await Self.log(1, quantity: 3, in: stores)
    let stored = try #require(try await stores.main.read { transaction in try ExpenseRecord.read(id: Self.expenseID, in: transaction) }.entry)
    #expect(!stored.isRemoved)
    let expense = stored.record
    #expect(expense.amountMinor == 3_600 && expense.currency == MoneyReadsFixture.currency("EUR") && expense.category == MoneyReadsFixture.category("groceries"))
    #expect(expense.merchant == "Corner" && expense.note == "3 × Preset 1")
    #expect(expense.occurredOn == Self.deviceDay && expense.loggedZone == "Asia/Dubai" && expense.loggedAtMillis == Self.loggedAt)
    #expect(expense.budget == nil && expense.goal == nil && expense.fromSavingsMinor == nil && expense.manualRate == nil && expense.receipt == nil && expense.cycle == nil)
    #expect(logged.expense.amountMinor == expense.amountMinor && logged.expense.id == Self.expenseID)
    let occurredOn = Ruleset.current.money == nil ? nil : Self.deviceDay
    #expect(try MemoirCommandBody(logged.command) == .expenseCreate(ExpenseCreation(id: Self.expenseID, source: .manual, occurredOn: occurredOn)))
  }

  @Test func shouldLogThePresetAsItStandsInsideTheWrite() async throws {
    let stores = try await Self.stores([P.preset(1, rank: "V")])
    let quantity = ExpensePresetQuantity.one
    let logged = try await stores.main.write { transaction in
      try ExpensePresetEdits.update(P.id(1), in: &transaction) { draft in
        draft.name = "Oat milk"
        draft.unitMinor = 700
      }
      return try ExpensePresetLog.log(
        P.id(1), quantity: quantity, id: Self.expenseID, on: Self.deviceDay, loggedAtMillis: Self.loggedAt, zone: "UTC", note: { $0.name },
        issuer: MoneyReadsFixture.issuer(on: SavingsFixture.today), in: &transaction)
    }
    #expect(logged.expense.amountMinor == 700 && logged.expense.note == "Oat milk")
  }

  @Test func shouldRefuseToLogARemovedOrMissingPresetAndWriteNothing() async throws {
    let stores = try await Self.stores([P.preset(1, rank: "V")])
    try await P.remove(1, in: stores.main)
    for number in [1, 2] {
      let refused = await P.refusal(in: stores.main) { transaction in
        _ = try ExpensePresetLog.log(
          P.id(number), quantity: .one, id: Self.expenseID, on: Self.deviceDay, loggedAtMillis: Self.loggedAt, zone: "UTC", note: { $0.name },
          issuer: MoneyReadsFixture.issuer(on: SavingsFixture.today), in: &transaction)
      }
      #expect(refused == .presetAbsent(P.id(number)))
    }
    #expect(try await stores.main.read { transaction in try ExpenseRecord.listing(in: transaction) }.entries.isEmpty)
    #expect(try await stores.main.read { transaction in try MemoirCommand.listing(in: transaction) }.entries.isEmpty)
  }
}
