import Foundation
import ShadowStore

/// An expense preset as the owner edits it; the currency is kept from the first write.
public struct ExpensePresetDraft: Hashable, Sendable {
  public var name: String
  public var unitMinor: Int64
  public var currency: CurrencyCode
  public var category: CategoryKey
  public var merchant: String?
  public var tap: StoredChoice<ExpensePresetTap>

  public init(name: String, unitMinor: Int64, currency: CurrencyCode, category: CategoryKey, merchant: String? = nil, tap: StoredChoice<ExpensePresetTap> = .known(.logNow)) {
    self.name = name
    self.unitMinor = unitMinor
    self.currency = currency
    self.category = category
    self.merchant = merchant
    self.tap = tap
  }

  public init(_ preset: ExpensePresetRecord) {
    self.init(name: preset.name, unitMinor: preset.unitMinor, currency: preset.currency, category: preset.category, merchant: preset.merchant, tap: preset.tap)
  }
}

/// The only writer of expense presets, in the caller's main-store write. Presets are settings: no command is issued, and nothing logged from a preset
/// changes when it does.
public enum ExpensePresetEdits {
  /// As many live presets as single-digit ranks can hold, so spreading their ranks again always finds room.
  public static let maximumPresets = ListRank.digits.count - 1

  /// A new preset joins after the last live one, the others keeping their ranks.
  @discardableResult
  public static func create(_ draft: ExpensePresetDraft, id: UUID, in transaction: inout WriteTransaction) throws(FinanceError) -> ExpensePresetRecord {
    guard case .absent = try reading(id, in: transaction) else { throw .presetExists(id) }
    let live = try livePresets(in: transaction)
    guard live.count < maximumPresets else { throw .presetLimitReached(maximum: maximumPresets) }
    var rank = ListRank.between(live.last?.rank, nil)
    if rank == nil { rank = try respread(live, in: &transaction, count: live.count + 1).last }
    guard let rank else { preconditionFailure("spreading ranks for one preset or more gives one for the last") }
    let preset = try validated(draft, id: id, rank: rank)
    try written { () throws(MemoirRecordError) in try preset.create(in: &transaction) }
    return preset
  }

  /// `nil`, writing nothing, when the change moves nothing. Refused when it moves the currency, which a preset keeps from its first write.
  @discardableResult
  public static func update(_ id: UUID, in transaction: inout WriteTransaction, _ change: (inout ExpensePresetDraft) -> Void) throws(FinanceError)
    -> ExpensePresetRecord?
  {
    let current = try present(id, in: transaction)
    var draft = ExpensePresetDraft(current)
    change(&draft)
    guard draft.currency == current.currency else { throw .presetFieldFixed(ExpensePresetField.currency.rawValue) }
    let edited = try validated(draft, id: id, rank: current.rank)
    guard edited != current else { return nil }
    try written { () throws(MemoirRecordError) in try ExpensePresetRecord.edit(id: id, in: &transaction) { $0 = edited } }
    return edited
  }

  /// Moves a live preset to `index` among the live presets, clamped to it, rewriting only that preset's rank. Only when no rank fits between its new
  /// neighbours (two devices gave them the same rank, or ranks grew to their longest) are every live preset's ranks spread out again. `nil` when the
  /// preset is already there.
  @discardableResult
  public static func reorder(_ id: UUID, toIndex index: Int, in transaction: inout WriteTransaction) throws(FinanceError) -> ExpensePresetRecord? {
    try reorder(id, in: &transaction) { _ in index }
  }

  /// Moves a live preset right after `previous`, or first when it is nil, as `reorder(_:toIndex:)` does. Refused when `previous` is not another live
  /// preset.
  @discardableResult
  public static func reorder(_ id: UUID, after previous: UUID?, in transaction: inout WriteTransaction) throws(FinanceError) -> ExpensePresetRecord? {
    try reorder(id, in: &transaction) { others throws(FinanceError) in
      guard let previous else { return 0 }
      guard let index = others.firstIndex(where: { $0.id == previous }) else { throw .presetAbsent(previous) }
      return index + 1
    }
  }

  /// Expenses logged from the preset keep everything they were logged with.
  public static func delete(_ id: UUID, in transaction: inout WriteTransaction) throws(FinanceError) {
    _ = try present(id, in: transaction)
    try written { () throws(MemoirRecordError) in _ = try ExpensePresetRecord.remove(ExpensePresetRecord.ref(id), in: &transaction) }
  }

  static func present(_ id: UUID, in transaction: borrowing WriteTransaction) throws(FinanceError) -> ExpensePresetRecord {
    switch try reading(id, in: transaction) {
    case .readable(let entry) where !entry.isRemoved: return entry.record
    case .readable, .absent: throw .presetAbsent(id)
    case .unreadable: throw .unreadable(ExpensePresetRecord.ref(id))
    }
  }

  private static func reorder(_ id: UUID, in transaction: inout WriteTransaction, index: ([ExpensePresetRecord]) throws(FinanceError) -> Int) throws(FinanceError)
    -> ExpensePresetRecord?
  {
    let preset = try present(id, in: transaction)
    let live = try livePresets(in: transaction)
    guard let from = live.firstIndex(where: { $0.id == id }) else { throw .presetAbsent(id) }
    var others = live
    others.remove(at: from)
    let to = min(max(try index(others), 0), others.count)
    guard to != from else { return nil }
    let lower = to > 0 ? others[to - 1].rank : nil
    let upper = to < others.count ? others[to].rank : nil
    if let rank = ListRank.between(lower, upper) {
      try written { () throws(MemoirRecordError) in try ExpensePresetRecord.edit(id: id, in: &transaction) { $0.rank = rank } }
      return try present(id, in: transaction)
    }
    others.insert(preset, at: to)
    _ = try respread(others, in: &transaction, count: others.count)
    return try present(id, in: transaction)
  }

  private static func validated(_ draft: ExpensePresetDraft, id: UUID, rank: ListRank) throws(FinanceError) -> ExpensePresetRecord {
    let preset = ExpensePresetRecord(
      id: id, name: trimmed(draft.name) ?? "", unitMinor: draft.unitMinor, currency: draft.currency, category: draft.category,
      merchant: draft.merchant.flatMap(trimmed), tap: draft.tap, rank: rank)
    try preset.validate()
    return preset
  }

  /// Gives `presets`, in order, ranks spread over single digits, and returns the ranks for `count` presets, the extra ones after them.
  private static func respread(_ presets: [ExpensePresetRecord], in transaction: inout WriteTransaction, count: Int) throws(FinanceError) -> [ListRank] {
    guard let ranks = ListRank.spread(count) else { throw .presetLimitReached(maximum: maximumPresets) }
    for (preset, rank) in zip(presets, ranks) where preset.rank != rank {
      try written { () throws(MemoirRecordError) in try ExpensePresetRecord.edit(id: preset.id, in: &transaction) { $0.rank = rank } }
    }
    return ranks
  }

  private static func livePresets(in transaction: borrowing WriteTransaction) throws(FinanceError) -> [ExpensePresetRecord] {
    do throws(StoreError) {
      return try ExpensePresetRecord.listing(in: transaction).entries.filter { !$0.isRemoved }.map(\.record).sorted(by: ExpensePresetRecord.precedes)
    } catch {
      throw FinanceError(error)
    }
  }

  private static func trimmed(_ text: String) -> String? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  private static func reading(_ id: UUID, in transaction: borrowing WriteTransaction) throws(FinanceError) -> MemoirReading<MemoirEntry<ExpensePresetRecord>> {
    do throws(StoreError) {
      return try ExpensePresetRecord.read(id: id, in: transaction)
    } catch {
      throw FinanceError(error)
    }
  }

  private static func written(_ body: () throws(MemoirRecordError) -> Void) throws(FinanceError) {
    do throws(MemoirRecordError) {
      try body()
    } catch {
      throw FinanceError(error)
    }
  }
}

extension ExpensePresetRecord {
  /// List order: by rank, two presets given the same rank on two devices by id.
  static func precedes(_ first: ExpensePresetRecord, _ second: ExpensePresetRecord) -> Bool {
    first.rank != second.rank ? first.rank < second.rank : first.id.uuidString < second.id.uuidString
  }
}
