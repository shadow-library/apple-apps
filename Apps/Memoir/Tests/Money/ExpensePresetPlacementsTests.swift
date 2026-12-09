import Foundation
import MemoirCore
import Testing

@testable import Memoir

@Suite("Expense preset placements", TestTimeLimit.standard)
@MainActor
struct ExpensePresetPlacementsTests {
  nonisolated private static let coffee = UUID(uuidString: "00000000-0000-7000-8000-0000000000c1")!
  nonisolated private static let shawarma = UUID(uuidString: "00000000-0000-7000-8000-0000000000c2")!

  nonisolated private static func draft(_ name: String, tap: ExpensePresetTap = .logNow) -> ExpensePresetDraft {
    ExpensePresetDraft(name: name, unitMinor: 450, currency: MoneyFixture.euro, category: MoneyFixture.food, tap: .known(tap))
  }

  @Test("should offer the Log sheet's presets in their order only while Money shows and one exists")
  func offersLogSheetPresets() async throws {
    let context = try await MoneyFixture.context()
    let model = LogPresetsModel(context: context)
    let reading = Task { await model.run() }
    defer { reading.cancel() }
    let withMoney = MemoirNavigationMap(.all)
    let withoutMoney = MemoirNavigationMap(try ModuleSelection([.quests, .hero]))

    _ = try await MoneyFixture.loaded(model.feed, "no presets")
    #expect(model.shown(in: withMoney).isEmpty)

    try await context.writer.write { _, transaction in
      _ = try ExpensePresetEdits.create(Self.draft("Coffee"), id: Self.coffee, in: &transaction)
      _ = try ExpensePresetEdits.create(Self.draft("Shawarma", tap: .asksQuantity), id: Self.shawarma, in: &transaction)
    }
    _ = try await MoneyFixture.loaded(model.feed, "both presets") { $0.count == 2 }
    #expect(model.shown(in: withMoney).map(\.id) == [Self.coffee, Self.shawarma])
    #expect(model.shown(in: withoutMoney).isEmpty)

    try await context.writer.write { _, transaction in try ExpensePresetEdits.delete(Self.coffee, in: &transaction) }
    _ = try await MoneyFixture.loaded(model.feed, "the deleted preset gone") { $0.count == 1 }
    #expect(model.shown(in: withMoney).map(\.id) == [Self.shawarma])
  }

  @Test("should show Today the first four presets in their order")
  func showsTodayTheFirstFour() async throws {
    let context = try await MoneyFixture.context()
    let names = ["Coffee", "Milk", "Bread", "Water", "Shawarma"]
    try await context.writer.write { _, transaction in
      for (index, name) in names.enumerated() {
        _ = try ExpensePresetEdits.create(Self.draft(name), id: UUID(uuidString: "00000000-0000-7000-8000-0000000000d\(index)")!, in: &transaction)
      }
    }
    let entries = try await ExpensePresetReads.load(in: context.stores)

    #expect(entries.count == 5)
    #expect(TodayPresets.shown(entries).map(\.preset.name) == ["Coffee", "Milk", "Bread", "Water"])
    #expect(TodayPresets.shown(Array(entries.prefix(2))).map(\.preset.name) == ["Coffee", "Milk"])
  }

  @Test("should save an expense as a preset named by its note, else its merchant, else its category, at its amount, logged in one tap")
  func savesAnExpenseAsAPreset() {
    func expense(note: String?, merchant: String?) -> ExpenseRecord {
      ExpenseRecord(
        id: Self.coffee, amountMinor: 1_250, currency: MoneyFixture.krone, occurredOn: TestClock.day0, category: MoneyFixture.transport, merchant: merchant,
        note: note, loggedAtMillis: 0)
    }

    let noted = ExpensePresetDraft(saving: expense(note: "Taxi home", merchant: "Cab Co"), categoryName: "Transport")
    #expect(
      noted
        == ExpensePresetDraft(
          name: "Taxi home", unitMinor: 1_250, currency: MoneyFixture.krone, category: MoneyFixture.transport, merchant: "Cab Co", tap: .known(.logNow)))
    #expect(ExpensePresetDraft(saving: expense(note: nil, merchant: "Cab Co"), categoryName: "Transport").name == "Cab Co")
    let bare = ExpensePresetDraft(saving: expense(note: nil, merchant: nil), categoryName: "Transport")
    #expect(bare.name == "Transport" && bare.merchant == nil)
  }

  @Test("should clear the logger's failure, so a refusal shown in a dismissed sheet does not reappear on the screen below")
  func clearsTheFailure() async throws {
    let context = try await MoneyFixture.context()
    try await context.writer.write { _, transaction in _ = try ExpensePresetEdits.create(Self.draft("Coffee"), id: Self.coffee, in: &transaction) }
    let entry = try #require(try await ExpensePresetReads.load(in: context.stores).first)
    let logger = ExpensePresetLogger(context: context)

    #expect(await logger.log(entry, quantity: 0) == nil)
    #expect(logger.failure != nil)
    logger.clearFailure()
    #expect(logger.failure == nil)
  }
}
