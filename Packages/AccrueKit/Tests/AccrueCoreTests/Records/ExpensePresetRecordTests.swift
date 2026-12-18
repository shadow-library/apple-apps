import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import Testing

@testable import AccrueCore

@Suite("ExpensePresetRecord", TestTimeLimit.quick)
struct ExpensePresetRecordTests {
  private static let milk = AccrueStoreFixture.uuid("0190f3a0-0000-7000-8000-0000000000e1")
  private static let shawarma = AccrueStoreFixture.uuid("0190f3a0-0000-7000-8000-0000000000e2")

  private static func preset(
    id: UUID = milk, name: String = "Milk", unitMinor: Int64 = 650, currency: String = "AED", merchant: String? = "Corner shop",
    tap: StoredChoice<ExpensePresetTap> = .known(.logNow), rank: String = "V"
  ) throws -> ExpensePresetRecord {
    ExpensePresetRecord(
      id: id, name: name, unitMinor: unitMinor, currency: try AccrueStoreFixture.currency(currency), category: try AccrueStoreFixture.category("groceries"),
      merchant: merchant, tap: tap, rank: try #require(ListRank(rank)))
  }

  private static func refusal(of preset: ExpensePresetRecord) -> FinanceError? {
    do throws(FinanceError) {
      try preset.validate()
      return nil
    } catch {
      return error
    }
  }

  @Test func shouldRoundTripEveryTapAndAnOptionalMerchant() async throws {
    let store = try AccrueStore.openInMemory()
    let presets = [
      try Self.preset(),
      try Self.preset(id: Self.shawarma, name: "Shawarma", unitMinor: 1_200, merchant: nil, tap: .known(.asksQuantity), rank: "l"),
      try Self.preset(id: AccrueStoreFixture.uuid("0190f3a0-0000-7000-8000-0000000000e3"), tap: .unknown("asks_weight"), rank: "z"),
    ]
    _ = try await store.write { transaction in for preset in presets { try preset.create(in: &transaction) } }
    let listing = try await store.read { transaction in try ExpensePresetRecord.listing(in: transaction) }
    #expect(listing.entries == presets.map { AccrueEntry(record: $0, isRemoved: false) })
    #expect(listing.unreadable == 0)
  }

  @Test func shouldStoreTheTapAndRankAsTheirFrozenText() async throws {
    let store = try AccrueStore.openInMemory()
    let preset = try Self.preset(id: Self.shawarma, tap: .known(.asksQuantity), rank: "a1")
    let changes = try await store.write { transaction in try preset.create(in: &transaction) }
    let fields = try #require(changes.first?.fields)
    #expect(fields["tap"] == .string("asks_quantity"))
    #expect(fields["rank"] == .string("a1"))
    #expect(fields["unit_minor"] == .int(650))
    #expect(Set(fields.keys) == ["name", "unit_minor", "currency", "category", "merchant", "tap", "rank", "removed"])
  }

  @Test func shouldRemoveAndRestoreAPreset() async throws {
    let store = try AccrueStore.openInMemory()
    let preset = try Self.preset()
    _ = try await store.write { transaction in try preset.create(in: &transaction) }
    _ = try await store.write { transaction in try ExpensePresetRecord.remove(preset.ref, in: &transaction) }
    #expect(try await store.read { transaction in try ExpensePresetRecord.read(id: preset.id, in: transaction) } == .readable(AccrueEntry(record: preset, isRemoved: true)))
    let restore = try await store.write { transaction in try ExpensePresetRecord.restore(preset.ref, in: &transaction) }
    #expect(restore.fields.keys.sorted() == ["removed"])
    #expect(try await store.read { transaction in try ExpensePresetRecord.read(id: preset.id, in: transaction) } == .readable(AccrueEntry(record: preset, isRemoved: false)))
  }

  @Test func shouldEditEveryFieldButTheFirstWrittenCurrency() async throws {
    let store = try AccrueStore.openInMemory()
    let preset = try Self.preset()
    let usd = try AccrueStoreFixture.currency("USD")
    _ = try await store.write { transaction in try preset.create(in: &transaction) }
    let refused = try await store.write { transaction -> String? in
      do throws(AccrueRecordError) {
        try ExpensePresetRecord.edit(id: preset.id, in: &transaction) { $0.currency = usd }
        return nil
      } catch {
        guard case .firstWriterField(_, let field) = error else { return "unexpected \(error)" }
        return field
      }
    }
    #expect(refused == "currency")
    let rank = try #require(ListRank("a"))
    let changes = try await store.write { transaction in
      try ExpensePresetRecord.edit(id: preset.id, in: &transaction) { edited in
        edited.name = "Oat milk"
        edited.unitMinor = 900
        edited.merchant = nil
        edited.tap = .known(.asksQuantity)
        edited.rank = rank
      }
    }
    #expect(changes.first.map { Set($0.fields.keys) } == ["name", "unit_minor", "merchant", "tap", "rank"])
  }

  @Test func shouldRefuseAPresetWithoutANameOrAnAmountAccrueTracks() throws {
    let aed = try AccrueStoreFixture.currency("AED")
    let maximum = try AmountInput.maximumMinorUnits(of: aed)
    let cases: [(ExpensePresetRecord, FinanceError?)] = [
      (try Self.preset(), nil),
      (try Self.preset(unitMinor: maximum), nil),
      (try Self.preset(name: ""), .presetNameRequired),
      (try Self.preset(name: " \n\t "), .presetNameRequired),
      (try Self.preset(unitMinor: 0), .amountNotPositive(0)),
      (try Self.preset(unitMinor: -1), .amountNotPositive(-1)),
      (try Self.preset(unitMinor: maximum + 1), .amountAboveMaximum(maximumMinor: maximum)),
    ]
    for (preset, expected) in cases { #expect(Self.refusal(of: preset) == expected, "\(preset.name) at \(preset.unitMinor)") }
  }
}
