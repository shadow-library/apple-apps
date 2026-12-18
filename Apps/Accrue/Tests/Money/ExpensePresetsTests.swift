import AccrueCore
import Foundation
import ShadowAppShell
import ShadowCore
import ShadowStore
import Testing

@testable import Accrue

@Suite("Expense presets", TestTimeLimit.standard)
@MainActor
struct ExpensePresetsTests {
  nonisolated private static let coffee = UUID(uuidString: "00000000-0000-7000-8000-0000000000a1")!
  nonisolated private static let milk = UUID(uuidString: "00000000-0000-7000-8000-0000000000a2")!
  nonisolated private static let shawarma = UUID(uuidString: "00000000-0000-7000-8000-0000000000a3")!

  private static func draft(
    _ name: String, minor: Int64 = 450, currency: CurrencyCode = MoneyFixture.euro, tap: StoredChoice<ExpensePresetTap> = .known(.logNow)
  ) -> ExpensePresetDraft {
    ExpensePresetDraft(name: name, unitMinor: minor, currency: currency, category: MoneyFixture.food, tap: tap)
  }

  private static func seed(_ context: AccrueScreenContext, _ presets: [(UUID, ExpensePresetDraft)]) async throws {
    for (id, draft) in presets {
      try await context.writer.write { _, transaction in _ = try ExpensePresetEdits.create(draft, id: id, in: &transaction) }
    }
  }

  private static func presets(_ context: AccrueScreenContext) async throws -> [ExpensePresetEntry] {
    try await ExpensePresetReads.load(in: context.store)
  }

  private static func form(_ context: AccrueScreenContext, editing: UUID? = nil, initial: ExpensePresetDraft? = nil) async throws -> ExpensePresetForm {
    let record = try await editing.asyncMap { id in try #require(try await presets(context).first { $0.id == id }).preset }
    return ExpensePresetForm(editing: record, initial: initial, options: try await MoneyFixture.options(context), context: context, locale: MoneyFixture.english)
  }

  @Test("should list the presets in their order and move one by its neighbour")
  func listsAndMoves() async throws {
    let context = try await MoneyFixture.context()
    try await Self.seed(context, [(Self.coffee, Self.draft("Coffee")), (Self.milk, Self.draft("Milk")), (Self.shawarma, Self.draft("Shawarma"))])
    let model = ExpensePresetsModel(context: context)
    let task = Task { await model.run() }
    defer { task.cancel() }
    let first = try await MoneyFixture.loaded(model.presets, "the presets") { $0.count == 3 }
    #expect(first.map(\.id) == [Self.coffee, Self.milk, Self.shawarma])
    #expect(model.canAdd)

    #expect(await model.move(from: [0], to: 3))
    _ = try await MoneyFixture.loaded(model.presets, "the move") { $0.map(\.id) == [Self.milk, Self.shawarma, Self.coffee] }
    #expect(model.failure == nil)
    #expect(await !model.move(from: [2], to: 3), "dropping a preset where it already is writes nothing")
    #expect(await model.move(from: [2], to: 0))
    _ = try await MoneyFixture.loaded(model.presets, "the second move") { $0.map(\.id) == [Self.coffee, Self.milk, Self.shawarma] }
  }

  @Test("should delete a preset and show the refusal when another device deleted it first")
  func deletes() async throws {
    let context = try await MoneyFixture.context()
    try await Self.seed(context, [(Self.coffee, Self.draft("Coffee")), (Self.milk, Self.draft("Milk"))])
    let model = ExpensePresetsModel(context: context)
    let task = Task { await model.run() }
    defer { task.cancel() }
    _ = try await MoneyFixture.loaded(model.presets, "the presets") { $0.count == 2 }

    #expect(await model.delete(Self.coffee))
    _ = try await MoneyFixture.loaded(model.presets, "the delete") { $0.map(\.id) == [Self.milk] }
    #expect(await !model.delete(Self.coffee))
    #expect(model.failure?.headline == String(localized: "That’s no longer available.", table: "Writing"))
  }

  @Test("should offer a new preset only below the most Shadow Accrue keeps")
  func limitsPresets() async throws {
    let context = try await MoneyFixture.context()
    let model = ExpensePresetsModel(context: context)
    let task = Task { await model.run() }
    defer { task.cancel() }
    _ = try await MoneyFixture.loaded(model.presets, "the empty list")
    #expect(model.canAdd)
    for index in 0..<ExpensePresetEdits.maximumPresets {
      try await Self.seed(context, [(UUID.v7(at: context.clock.now()), Self.draft("Preset \(index)"))])
    }
    _ = try await MoneyFixture.loaded(model.presets, "the full list") { $0.count == ExpensePresetEdits.maximumPresets }
    #expect(!model.canAdd)

    let form = try await Self.form(context)
    form.name = "One more"
    form.priceText = "1.00"
    #expect(await form.save() == nil)
    #expect(form.failure?.headline == String(localized: "That’s the most presets Shadow Accrue can keep. Delete one first.", table: "Writing"))
  }

  @Test("should create a preset from the form with the trimmed name, the typed price and what a tap does")
  func createsFromTheForm() async throws {
    let context = try await MoneyFixture.context()
    let form = try await Self.form(context)
    #expect(!form.canSave && !form.hasChanges)
    form.name = "  Shawarma "
    form.priceText = "12.50"
    form.merchant = " Corner Grill "
    form.asksQuantity = true
    #expect(form.canSave)
    let id = try #require(await form.save())

    let preset = try #require(try await Self.presets(context).first).preset
    #expect(preset.id == id)
    #expect(preset.name == "Shawarma" && preset.unitMinor == 1_250 && preset.merchant == "Corner Grill")
    #expect(preset.currency == MoneyFixture.euro && preset.tap == .known(.asksQuantity))
    #expect(try await MoneyFixture.expenseEntries(context).isEmpty, "saving a preset logs nothing")
  }

  @Test("should not save a blank name, an unreadable price or a price of nothing, and say what is wrong with the price")
  func validates() async throws {
    let context = try await MoneyFixture.context()
    let form = try await Self.form(context)
    form.priceText = "4.50"
    #expect(!form.canSave, "no name yet")
    form.name = "   "
    #expect(!form.canSave)
    #expect(form.nameIssue != nil)
    form.name = "Coffee"
    #expect(form.nameIssue == nil && form.canSave)
    for text in ["", "abc", "0", "0.00", "-3"] {
      form.priceText = text
      #expect(!form.canSave, "\(text)")
    }
    form.priceText = "abc"
    #expect(form.priceIssue != nil)
    form.priceText = ""
    #expect(form.priceIssue == nil, "an empty price is waiting, not wrong")
    #expect(await form.save() == nil)
    #expect(try await Self.presets(context).isEmpty)
  }

  @Test("should read the price with the owner's locale")
  func readsTheLocale() async throws {
    let context = try await MoneyFixture.context()
    let form = ExpensePresetForm(options: try await MoneyFixture.options(context), context: context, locale: MoneyFixture.german)
    form.name = "Kaffee"
    form.priceText = "4,50"
    #expect(try form.price.get() == 450)
    #expect(await form.save() != nil)
    #expect(try await Self.presets(context).first?.preset.unitMinor == 450)
  }

  @Test("should start from an expense's terms, and be saveable without a change")
  func startsFromADraft() async throws {
    let context = try await MoneyFixture.context()
    let initial = ExpensePresetDraft(
      name: "Corner Grill", unitMinor: 3_600, currency: MoneyFixture.krone, category: MoneyFixture.transport, merchant: "Grill", tap: .known(.asksQuantity))
    let form = try await Self.form(context, initial: initial)
    #expect(form.name == "Corner Grill" && form.priceText == "36.00" && form.currency == MoneyFixture.krone)
    #expect(form.category == MoneyFixture.transport && form.merchant == "Grill" && form.asksQuantity)
    #expect(!form.hasChanges && form.canSave)
    #expect(await form.save() != nil)
    #expect(try await Self.presets(context).first?.preset.currency == MoneyFixture.krone)
  }

  @Test("should offer a currency or category the preset holds that the vault no longer offers, and keep the currency")
  func keepsStoredValues() async throws {
    let context = try await MoneyFixture.context(enabled: [MoneyFixture.euro])
    let gone = CategoryKey("vanished")!
    let stored = ExpensePresetDraft(name: "Ramen", unitMinor: 900, currency: MoneyFixture.yen, category: gone)
    try await Self.seed(context, [(Self.coffee, stored)])
    let form = try await Self.form(context, editing: Self.coffee)
    #expect(form.isEditing && form.currencies.first == MoneyFixture.yen && form.currencies.contains(MoneyFixture.euro))
    #expect(form.categories.first == gone)
    form.name = "Ramen bowl"
    #expect(await form.save() == Self.coffee)
    let preset = try #require(try await Self.presets(context).first).preset
    #expect(preset.name == "Ramen bowl" && preset.currency == MoneyFixture.yen && preset.category == gone)
  }

  @Test("should write only the fields the owner moved so another device's change to the rest stays")
  func editsOnlyWhatMoved() async throws {
    let context = try await MoneyFixture.context()
    try await Self.seed(context, [(Self.coffee, Self.draft("Coffee"))])
    let form = try await Self.form(context, editing: Self.coffee)
    #expect(!form.canSave)
    _ = try await context.writer.write { _, transaction in
      try ExpensePresetEdits.update(Self.coffee, in: &transaction) { $0.category = MoneyFixture.transport }
    }
    form.priceText = "5.00"
    #expect(form.canSave)
    #expect(await form.save() == Self.coffee)
    let preset = try #require(try await Self.presets(context).first).preset
    #expect(preset.unitMinor == 500 && preset.category == MoneyFixture.transport)
  }

  @Test("should show that the preset is gone when it was deleted on another device while the form was open")
  func refusesAGonePreset() async throws {
    let context = try await MoneyFixture.context()
    try await Self.seed(context, [(Self.coffee, Self.draft("Coffee"))])
    let form = try await Self.form(context, editing: Self.coffee)
    try await context.writer.write { _, transaction in try ExpensePresetEdits.delete(Self.coffee, in: &transaction) }
    form.name = "Espresso"
    #expect(await form.save() == nil)
    #expect(form.failure?.headline == String(localized: "That’s no longer available.", table: "Writing"))
    #expect(try await Self.presets(context).isEmpty)
  }

  @Test("should not edit a preset whose tap a newer version wrote")
  func readsOnlyUnknownTap() async throws {
    let context = try await MoneyFixture.context()
    try await Self.seed(context, [(Self.coffee, Self.draft("Coffee", tap: .unknown("asks_twice")))])
    let form = try await Self.form(context, editing: Self.coffee)
    #expect(form.isReadOnly)
    form.name = "Espresso"
    #expect(!form.canSave)
  }
}

extension Optional {
  fileprivate func asyncMap<T>(_ transform: (Wrapped) async throws -> T) async rethrows -> T? {
    guard let self else { return nil }
    return try await transform(self)
  }
}
