import Foundation
import ShadowCore
import ShadowStore

/// A savings goal as the owner edits it. Its currency, that of the savings it fills from, is kept from the first write.
public struct GoalDraft: Hashable, Sendable {
  public var name: String
  public var symbol: String
  public var targetMinor: Int64
  public var currency: CurrencyCode
  public var targetDate: LocalDate?

  public init(name: String, symbol: String, targetMinor: Int64, currency: CurrencyCode, targetDate: LocalDate? = nil) {
    self.name = name
    self.symbol = symbol
    self.targetMinor = targetMinor
    self.currency = currency
    self.targetDate = targetDate
  }

  public init(_ goal: SavingsGoalRecord) {
    self.init(name: goal.name, symbol: goal.symbol, targetMinor: goal.targetMinor, currency: goal.currency, targetDate: goal.targetDate)
  }
}

/// The only writer of savings goals, in the caller's write. `today` is the account's day.
public enum GoalEdits {
  /// A new goal joins after the last active one, the goals already active keeping their ranks. Its currency must have a monthly budget, the only thing
  /// that puts anything into savings; each currency holds its own `SavingsRules.maximumActiveGoals`.
  @discardableResult
  public static func create(_ draft: GoalDraft, id: UUID, today: LocalDate, in transaction: inout WriteTransaction) throws(FinanceError) -> SavingsGoalRecord {
    let name = try required(draft.name, else: .goalNameRequired)
    let symbol = try required(draft.symbol, else: .goalSymbolRequired)
    try checkTarget(draft.targetMinor, currency: draft.currency)
    guard try Budgets.live(in: transaction).currencies.contains(draft.currency) else { throw .currencyNotBudgeted(draft.currency) }
    if let date = draft.targetDate { try checkTargetDate(date, today: today) }
    guard case .absent = try reading(id, in: transaction) else { throw .goalExists(id) }
    let active = try activeGoals(in: transaction)
    guard active.count(where: { $0.currency == draft.currency }) < SavingsRules.maximumActiveGoals else { throw .goalLimitReached(maximum: SavingsRules.maximumActiveGoals) }
    var rank = ListRank.between(active.last?.rank, nil)
    if rank == nil { rank = try respread(active, in: &transaction, count: active.count + 1).last }
    guard let rank else { preconditionFailure("spreading ranks for one goal or more gives one for the last") }
    let goal = SavingsGoalRecord(
      id: id, name: name, symbol: symbol, targetMinor: draft.targetMinor, currency: draft.currency, targetDate: draft.targetDate, rank: rank, createdOn: today)
    try written { () throws(AccrueRecordError) in try goal.create(in: &transaction) }
    return goal
  }

  /// `nil`, writing nothing, when the change moves nothing. A bought or abandoned goal keeps its target and date; its name and symbol can still change.
  /// The target date is checked only when it moves, so a goal whose date has passed can still be renamed.
  @discardableResult
  public static func update(_ id: UUID, today: LocalDate, in transaction: inout WriteTransaction, _ change: (inout GoalDraft) -> Void) throws(FinanceError)
    -> SavingsGoalRecord?
  {
    let current = try present(id, in: transaction)
    let opening = GoalDraft(current)
    var draft = opening
    change(&draft)
    guard draft != opening else { return nil }
    guard draft.currency == opening.currency else { throw .goalCurrencyFixed }
    var updated = current
    updated.name = try required(draft.name, else: .goalNameRequired)
    updated.symbol = try required(draft.symbol, else: .goalSymbolRequired)
    if draft.targetMinor != opening.targetMinor || draft.targetDate != opening.targetDate {
      guard current.state == .known(.active) else { throw .goalNotActive(id) }
      try checkTarget(draft.targetMinor, currency: current.currency)
      if let date = draft.targetDate, date != opening.targetDate { try checkTargetDate(date, today: today) }
      updated.targetMinor = draft.targetMinor
      updated.targetDate = draft.targetDate
    }
    guard updated != current else { return nil }
    let edited = updated
    try written { () throws(AccrueRecordError) in try SavingsGoalRecord.edit(id: id, in: &transaction) { $0 = edited } }
    return edited
  }

  /// Moves an active goal to `index` in the fill order of the active goals, clamped to it, rewriting only that goal's rank. Only when no rank fits between
  /// its new neighbours (two devices gave them the same rank, or ranks grew to their longest) are every active goal's ranks spread out again. `nil` when
  /// the goal is already there.
  @discardableResult
  public static func reorder(_ id: UUID, toIndex index: Int, in transaction: inout WriteTransaction) throws(FinanceError) -> SavingsGoalRecord? {
    try reorder(id, in: &transaction) { _ in index }
  }

  /// Moves an active goal right after `previous` in the fill order of the active goals, or first when it is nil, as `reorder(_:toIndex:)` does: a screen
  /// that lists only some of the active goals (those in one currency, say) places the goal by its neighbour, whatever lies between. Refused when
  /// `previous` is not another active goal.
  @discardableResult
  public static func reorder(_ id: UUID, after previous: UUID?, in transaction: inout WriteTransaction) throws(FinanceError) -> SavingsGoalRecord? {
    try reorder(id, in: &transaction) { others throws(FinanceError) in
      guard let previous else { return 0 }
      guard let index = others.firstIndex(where: { $0.id == previous }) else { throw .goalNotActive(previous) }
      return index + 1
    }
  }

  private static func reorder(_ id: UUID, in transaction: inout WriteTransaction, index: ([SavingsGoalRecord]) throws(FinanceError) -> Int) throws(FinanceError)
    -> SavingsGoalRecord?
  {
    let goal = try present(id, in: transaction)
    guard goal.state == .known(.active) else { throw .goalNotActive(id) }
    let active = try activeGoals(in: transaction)
    guard let from = active.firstIndex(where: { $0.id == id }) else { throw .goalNotActive(id) }
    var others = active
    others.remove(at: from)
    let to = min(max(try index(others), 0), others.count)
    guard to != from else { return nil }
    let lower = to > 0 ? others[to - 1].rank : nil
    let upper = to < others.count ? others[to].rank : nil
    if let rank = ListRank.between(lower, upper) {
      try written { () throws(AccrueRecordError) in try SavingsGoalRecord.edit(id: id, in: &transaction) { $0.rank = rank } }
      return try present(id, in: transaction)
    }
    others.insert(goal, at: to)
    _ = try respread(others, in: &transaction, count: others.count)
    return try present(id, in: transaction)
  }

  /// Refused while no expense names the goal, so a goal is bought by recording what bought it. Whatever the goal's share held beyond its draws returns to
  /// savings.
  @discardableResult
  public static func markBought(_ id: UUID, in transaction: inout WriteTransaction) throws(FinanceError) -> SavingsGoalRecord {
    let goal = try present(id, in: transaction)
    guard goal.state == .known(.active) else { throw .goalNotActive(id) }
    guard try FinanceLedger.load(from: transaction).expenses.contains(where: { $0.goal == id }) else { throw .goalNotPurchased(id) }
    try written { () throws(AccrueRecordError) in try SavingsGoalRecord.edit(id: id, in: &transaction) { $0.state = .known(.bought) } }
    return try present(id, in: transaction)
  }

  /// Its share returns to savings for the goals after it.
  @discardableResult
  public static func abandon(_ id: UUID, in transaction: inout WriteTransaction) throws(FinanceError) -> SavingsGoalRecord {
    let goal = try present(id, in: transaction)
    guard goal.state == .known(.active) else { throw .goalNotActive(id) }
    try written { () throws(AccrueRecordError) in try SavingsGoalRecord.edit(id: id, in: &transaction) { $0.state = .known(.abandoned) } }
    return try present(id, in: transaction)
  }

  /// A goal in any state; expenses naming it keep the name, and what they drew counts as any other withdrawal.
  public static func delete(_ id: UUID, in transaction: inout WriteTransaction) throws(FinanceError) {
    _ = try present(id, in: transaction)
    try written { () throws(AccrueRecordError) in _ = try SavingsGoalRecord.remove(SavingsGoalRecord.ref(id), in: &transaction) }
  }

  /// Gives `goals`, in order, ranks spread over single digits, and returns the ranks for `count` goals, the extra ones after them.
  private static func respread(_ goals: [SavingsGoalRecord], in transaction: inout WriteTransaction, count: Int) throws(FinanceError) -> [ListRank] {
    guard let ranks = ListRank.spread(count) else { throw .goalLimitReached(maximum: SavingsRules.maximumActiveGoals) }
    for (goal, rank) in zip(goals, ranks) where goal.rank != rank {
      try written { () throws(AccrueRecordError) in try SavingsGoalRecord.edit(id: goal.id, in: &transaction) { $0.rank = rank } }
    }
    return ranks
  }

  private static func activeGoals(in transaction: borrowing WriteTransaction) throws(FinanceError) -> [SavingsGoalRecord] {
    let listing: AccrueListing<AccrueEntry<SavingsGoalRecord>>
    do throws(StoreError) {
      listing = try SavingsGoalRecord.listing(in: transaction)
    } catch {
      throw FinanceError(error)
    }
    return listing.entries.filter { !$0.isRemoved && $0.record.state == .known(.active) }.map(\.record).sorted(by: SavingsGoalRecord.precedes)
  }

  private static func required(_ text: String, else error: FinanceError) throws(FinanceError) -> String {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { throw error }
    return trimmed
  }

  private static func checkTarget(_ target: Int64, currency: CurrencyCode) throws(FinanceError) {
    guard target > 0 else { throw .goalTargetNotPositive(target) }
    try AmountLimits.check(target, currency: currency, requiresPositive: true)
  }

  private static func checkTargetDate(_ date: LocalDate, today: LocalDate) throws(FinanceError) {
    guard date >= today else { throw .goalTargetDatePassed(earliest: today) }
  }

  private static func present(_ id: UUID, in transaction: borrowing WriteTransaction) throws(FinanceError) -> SavingsGoalRecord {
    switch try reading(id, in: transaction) {
    case .readable(let entry) where !entry.isRemoved: return entry.record
    case .readable, .absent: throw .goalAbsent(id)
    case .unreadable: throw .unreadable(SavingsGoalRecord.ref(id))
    }
  }

  private static func reading(_ id: UUID, in transaction: borrowing WriteTransaction) throws(FinanceError) -> AccrueReading<AccrueEntry<SavingsGoalRecord>> {
    do throws(StoreError) {
      return try SavingsGoalRecord.read(id: id, in: transaction)
    } catch {
      throw FinanceError(error)
    }
  }

  private static func written(_ body: () throws(AccrueRecordError) -> Void) throws(FinanceError) {
    do throws(AccrueRecordError) {
      try body()
    } catch {
      throw FinanceError(error)
    }
  }
}
