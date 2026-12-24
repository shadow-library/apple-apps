import Foundation
import ShadowCore
import ShadowStore
import ShadowTestSupport
import Testing

@testable import AccrueCore

@Suite("Category edits", TestTimeLimit.quick)
struct CategoryEditsTests {
  private static let food = CategoryKey("food")!
  private static let groceries = CategoryKey("groceries")!

  private static func store(_ records: [any AccrueRecord] = []) async throws -> VaultStore {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(store, [AccountSettingsRecord()] + records)
    return store
  }

  private static func set(_ key: CategoryKey, _ essential: Bool?, in store: VaultStore) async throws -> ExpenseCategoryRecord? {
    try await store.write { transaction in try CategoryEdits.setEssential(key, essential, label: "Label", in: &transaction) }
  }

  private static func records(in store: VaultStore) async throws -> [ExpenseCategoryRecord] {
    try await store.read { transaction in try ExpenseCategoryRecord.listing(in: transaction) }.entries.map(\.record)
  }

  private static func essentials(in store: VaultStore) async throws -> CategoryEssentials {
    CategoryEssentials(records: try await records(in: store))
  }

  @Test func shouldWriteTheRecordOfACategoryWithoutOneWithoutItsArchivedFlag() async throws {
    let store = try await Self.store()
    #expect(try await Self.essentials(in: store).essential(Self.food) == .byDefault(false))
    let written = try await Self.set(Self.food, true, in: store)
    #expect(written == ExpenseCategoryRecord(key: Self.food, label: "Label", essential: true))
    #expect(try await Self.records(in: store) == [ExpenseCategoryRecord(key: Self.food, label: "Label", essential: true)], "an absent flag reads unarchived")
    #expect(try await Self.essentials(in: store).essential(Self.food) == .byOwner(true))
    let stored = try await store.read { transaction in try transaction.state(of: AccrueKey.expenseCategory(Self.food).ref) }
    guard case .record(let state)? = stored else {
      Issue.record("the category is a record")
      return
    }
    #expect(state.fields[ExactString(ExpenseCategoryField.archived.rawValue)] == nil, "the archived flag is never written")
    #expect(state.fields[ExactString(ExpenseCategoryField.essential.rawValue)] != nil)
  }

  @Test func shouldArchiveAndBringBackACategoryWritingOnlyThatFlag() async throws {
    let store = try await Self.store([ExpenseCategoryRecord(key: Self.groceries, label: "Weekly shop", essential: false)])
    let archive = { (key: CategoryKey, archived: Bool) in
      try await store.write { transaction in try CategoryEdits.setArchived(key, archived, label: "Label", in: &transaction) }
    }
    #expect(try await archive(Self.food, false) == nil, "a category without a record is not archived")
    _ = try await archive(Self.food, true)
    _ = try await archive(Self.groceries, true)
    #expect(try await archive(Self.groceries, true) == nil, "an archive already recorded writes nothing")
    #expect(
      try await Self.records(in: store).sorted { $0.label < $1.label } == [
        ExpenseCategoryRecord(key: Self.food, label: "Label", archived: true), ExpenseCategoryRecord(key: Self.groceries, label: "Weekly shop", archived: true, essential: false),
      ])
    let stored = try await store.read { transaction in try transaction.state(of: AccrueKey.expenseCategory(Self.food).ref) }
    guard case .record(let state)? = stored else { throw AccrueFixtureError(description: "the category is a record") }
    #expect(state.fields[ExactString(ExpenseCategoryField.essential.rawValue)] == nil, "the essential choice is never written")
    _ = try await archive(Self.food, false)
    #expect(try await Self.records(in: store).first { $0.label == "Label" }?.archived == false)
  }

  @Test(arguments: ["uncat", "subs"])
  func shouldRefuseToArchiveACategoryExpensesFallBackTo(_ key: String) async throws {
    let category = MoneyReadsFixture.category(key)
    let store = try await Self.store()
    let error = await #expect(throws: StoreError.self) {
      try await store.write { transaction in _ = try CategoryEdits.setArchived(category, true, label: "Label", in: &transaction) }
    }
    guard case .aborted(FinanceError.categoryPermanent(category))? = error else { throw AccrueFixtureError(description: "not \(String(describing: error))") }
    #expect(try await Self.records(in: store).isEmpty)
    try await MoneyReadsFixture.seed(store, [ExpenseCategoryRecord(key: category, label: "Label", archived: true)])
    try await store.write { transaction in _ = try CategoryEdits.setArchived(category, false, label: "Label", in: &transaction) }
    #expect(try await Self.records(in: store).map(\.archived) == [false], "one archived elsewhere can come back")
  }

  @Test func shouldKeepAnArchiveFromADeviceWhoseWriteHadNotArrived() async throws {
    for essentialLater in [true, false] {
      let replicas = try await CausalReplicas(CausalReplicaSetup(count: 2, registry: AccrueSchema.registry))
      let archive: @Sendable (inout WriteTransaction) throws -> Void = { transaction in
        _ = try CategoryEdits.setArchived(Self.food, true, label: "Food", in: &transaction)
      }
      let choose: @Sendable (inout WriteTransaction) throws -> Void = { transaction in
        _ = try CategoryEdits.setEssential(Self.food, true, label: "Food", in: &transaction)
      }
      if essentialLater {
        try await replicas.write(0, archive)
        await replicas.advanceClock(of: 1, by: .seconds(1))
        try await replicas.write(1, choose)
      } else {
        try await replicas.write(1, choose)
        await replicas.advanceClock(of: 0, by: .seconds(1))
        try await replicas.write(0, archive)
      }
      try await replicas.settle()
      for index in 0..<2 {
        let records = try await replicas.store(index).read { transaction in try ExpenseCategoryRecord.listing(in: transaction) }.entries.map(\.record)
        #expect(records == [ExpenseCategoryRecord(key: Self.food, label: "Food", archived: true, essential: true)], "replica \(index), essential later: \(essentialLater)")
      }
    }
  }

  @Test func shouldChangeOnlyTheEssentialFlagOfAnExistingRecord() async throws {
    let store = try await Self.store([ExpenseCategoryRecord(key: Self.groceries, label: "Weekly shop", archived: true)])
    #expect(try await Self.essentials(in: store).isEssential(Self.groceries), "groceries are essential by default")
    _ = try await Self.set(Self.groceries, false, in: store)
    #expect(try await Self.records(in: store) == [ExpenseCategoryRecord(key: Self.groceries, label: "Weekly shop", archived: true, essential: false)])
    #expect(try await Self.essentials(in: store).essential(Self.groceries) == .byOwner(false))
  }

  @Test func shouldGoBackToTheDefaultWhenCleared() async throws {
    let store = try await Self.store([ExpenseCategoryRecord(key: Self.groceries, label: "Groceries", essential: false)])
    _ = try await Self.set(Self.groceries, nil, in: store)
    #expect(try await Self.essentials(in: store).essential(Self.groceries) == .byDefault(true))
    #expect(try await Self.records(in: store).first?.essential == nil)
  }

  @Test func shouldWriteNothingWhenTheChoiceIsAlreadyRecorded() async throws {
    let store = try await Self.store([ExpenseCategoryRecord(key: Self.food, label: "Food", essential: true)])
    let logged = try await store.pendingChanges(limit: Int.max).count
    #expect(try await Self.set(Self.food, true, in: store) == nil)
    #expect(try await Self.set(Self.groceries, nil, in: store) == nil, "clearing a choice never made writes no record")
    #expect(try await store.pendingChanges(limit: Int.max).count == logged)
    #expect(try await Self.records(in: store).count == 1)
  }

  private static func refusal(in store: VaultStore, _ body: @escaping @Sendable (inout WriteTransaction) throws -> Void) async throws -> FinanceError? {
    do {
      try await store.write { transaction in try body(&transaction) }
      return nil
    } catch {
      guard case .aborted(let inner as FinanceError) = error else { throw error }
      return inner
    }
  }

  private static func add(_ name: String, in store: VaultStore) async throws -> ExpenseCategoryRecord {
    try await store.write { transaction in try CategoryEdits.add(named: name, in: &transaction) }
  }

  @Test func shouldAddACategoryUnderAKeyFromItsName() async throws {
    let store = try await Self.store()
    #expect(try await Self.add("  Pets & Vets ", in: store) == ExpenseCategoryRecord(key: CategoryKey("pets_vets")!, label: "Pets & Vets"))
    #expect(try await Self.add("Café", in: store).categoryKey.key == "cafe")
    let greek = try await Self.add("Βιβλία", in: store)
    #expect(greek.label == "Βιβλία" && greek.categoryKey.key.hasPrefix("own_"))
    #expect(try await Self.add(String(repeating: "long ", count: 20), in: store).categoryKey.key.utf8.count <= CategoryKey.maximumLength)
    #expect(try await Self.records(in: store).count == 4)
  }

  @Test func shouldRefuseANameAlreadyTakenWhateverItsCaseAndAccents() async throws {
    let store = try await Self.store()
    _ = try await Self.add("Café", in: store)
    #expect(try await Self.refusal(in: store) { transaction in _ = try CategoryEdits.add(named: "CAFE", in: &transaction) } == .categoryExists(CategoryKey("cafe")!))
    #expect(try await Self.refusal(in: store) { transaction in _ = try CategoryEdits.add(named: "Food", in: &transaction) } == .categoryExists(Self.food))
    #expect(try await Self.refusal(in: store) { transaction in _ = try CategoryEdits.add(named: "  ", in: &transaction) } == .categoryNameRequired)
  }

  @Test func shouldRenameTheOwnersOwnCategoryAndKeepItsKey() async throws {
    let store = try await Self.store()
    let pets = try await Self.add("Pets", in: store).categoryKey
    let renamed = try await store.write { transaction in try CategoryEdits.rename(pets, to: "Animals", in: &transaction) }
    #expect(renamed == ExpenseCategoryRecord(key: pets, label: "Animals"))
    #expect(try await store.write { transaction in try CategoryEdits.rename(pets, to: "Animals", in: &transaction) } == nil)
    #expect(try await Self.add("Pets", in: store).categoryKey.key == "pets_2", "a new category never takes another's expenses")
    #expect(try await Self.refusal(in: store) { transaction in _ = try CategoryEdits.rename(pets, to: "pets", in: &transaction) } == .categoryExists(CategoryKey("pets_2")!))
    #expect(try await Self.refusal(in: store) { transaction in _ = try CategoryEdits.rename(Self.food, to: "Meals", in: &transaction) } == .categoryPermanent(Self.food))
  }

  @Test func shouldBringBackAnArchivedCategoryAddedAgain() async throws {
    let store = try await Self.store()
    let pets = try await Self.add("Pets", in: store).categoryKey
    _ = try await store.write { transaction in try CategoryEdits.setArchived(pets, true, label: "Pets", in: &transaction) }
    #expect(try await Self.add("pets", in: store) == ExpenseCategoryRecord(key: pets, label: "Pets"))
    #expect(try await Self.records(in: store) == [ExpenseCategoryRecord(key: pets, label: "Pets")])
  }

  @Test func shouldCarryTheOwnersCategoryNameToItsExpensesTotalsAndPresets() async throws {
    let store = try await Self.store()
    let today = LocalDate(isoString: "2026-11-24")!
    let euro = CurrencyCode("EUR")!
    let pets = try await Self.add("Pets", in: store).categoryKey
    let expense = ExpenseRecord(id: UUID(), amountMinor: 1_200, currency: euro, occurredOn: today, category: pets, loggedAtMillis: 1)
    let preset = ExpensePresetDraft(name: "Cat food", unitMinor: 900, currency: euro, category: pets)
    try await store.write { transaction in
      _ = try BudgetEdits.create(BudgetDraft(currency: euro, period: .monthly), id: BudgetRecord.monthlyID(for: euro), today: today, in: &transaction)
      _ = try ExpenseEdits.create(expense, today: today, in: &transaction)
      _ = try ExpensePresetEdits.create(preset, id: UUID(), in: &transaction)
      _ = try CategoryEdits.rename(pets, to: "Animals", in: &transaction)
    }

    let (book, budgets) = try await store.read { transaction in (try MoneyBook.load(from: transaction), try BudgetBook.load(from: transaction)) }
    let listing = try ExpenseListing.make(book, budgets: budgets, query: ExpenseQuery(filter: ExpenseFilter(), search: "", sort: .newest, page: .all))
    #expect(listing.rows.items.map(\.categoryLabel) == ["Animals"] && listing.hasExpenses)
    let unmatched = try ExpenseListing.make(book, budgets: budgets, query: ExpenseQuery(filter: ExpenseFilter(), search: "nothing", sort: .newest, page: .all))
    #expect(unmatched.rows.items.isEmpty && unmatched.hasExpenses, "an empty search is not an empty account")
    #expect(try await ExpensePresetReads.load(in: store).map(\.categoryLabel) == ["Animals"])
  }

  @Test func shouldAddOneCategoryWhenTwoDevicesAddTheSameName() async throws {
    let replicas = try await CausalReplicas(CausalReplicaSetup(count: 2, registry: AccrueSchema.registry, seed: 9))
    for index in 0..<2 { _ = try await replicas.write(index) { transaction in try CategoryEdits.add(named: "Pets", in: &transaction) } }
    try await replicas.settle()
    for index in 0..<2 { #expect(try await Self.records(in: replicas.store(index)).map(\.label) == ["Pets"]) }
  }
}
