import Foundation
import ShadowStore

/// A budget that counts: a readable one not deleted, or Home, which cannot be deleted. Amounts are read with any staged change whose day has come, and
/// clamped at zero, since a merge can combine values no single write made.
public struct LiveBudget: Hashable, Sendable, Identifiable {
  public let record: BudgetRecord
  let accountLimitMinor: Int64?

  init(record: BudgetRecord, settings: AccountSettingsRecord?) {
    self.record = record
    accountLimitMinor = record.isHome ? HomeBudget.accountLimitMinor(settings, currency: record.currency) : nil
  }

  public var id: UUID { record.id }
  public var isHome: Bool { record.isHome }
  public var currency: CurrencyCode { record.currency }

  public func limitMinor(on date: LocalDate) -> Int64? {
    limitStaging.value(on: date).map { max(0, $0) }
  }

  /// The limit a period is measured against: the one in force on its last day.
  public func limitMinor(for period: BudgetPeriod) -> Int64? {
    limitMinor(on: period.end)
  }

  public func pendingLimit(on date: LocalDate) -> StagedAmount? {
    limitStaging.pending(on: date)
  }

  public func oneOffFromMinor(on date: LocalDate) -> Int64? {
    oneOffStaging.value(on: date).map { max(0, $0) }
  }

  public func pendingOneOff(on date: LocalDate) -> StagedAmount? {
    oneOffStaging.pending(on: date)
  }

  public func period(containing date: LocalDate) -> BudgetPeriod? {
    BudgetPeriod.containing(date, of: record.period)
  }

  public func covers(_ date: LocalDate) -> Bool {
    period(containing: date) != nil
  }

  var limitStaging: BudgetStaging { BudgetStaging(base: record.limitMinor ?? accountLimitMinor, staged: record.stagedLimit) }
  var oneOffStaging: BudgetStaging { BudgetStaging(base: record.oneOffFromMinor, staged: record.stagedOneOff) }
}

/// The vault's live budgets, Home first and then by the day each was created. Home is listed once `HomeBudget.ensure` has written it; until then
/// `homeCurrency` is the account's default currency.
public struct Budgets: Equatable, Sendable {
  public let live: [LiveBudget]
  public let homeCurrency: CurrencyCode?
  public let unreadable: Int

  public init(_ listing: MemoirListing<MemoirEntry<BudgetRecord>>, settings: AccountSettingsRecord?) {
    live = listing.entries.filter { !$0.isRemoved || $0.record.isHome }.map { LiveBudget(record: $0.record, settings: settings) }.sorted(by: Self.precedes)
    homeCurrency = live.first(where: \.isHome)?.currency ?? settings?.defaultCurrency
    unreadable = listing.unreadable
  }

  public static func live<Source: RecordSource & ~Copyable>(in source: borrowing Source) throws(FinanceError) -> Budgets {
    let listing: MemoirListing<MemoirEntry<BudgetRecord>>
    do throws(StoreError) {
      listing = try BudgetRecord.listing(in: source)
    } catch {
      throw FinanceError(error)
    }
    return Budgets(listing, settings: try FinanceLedger.settings(in: source))
  }

  public var home: LiveBudget? { live.first(where: \.isHome) }

  public func budget(_ id: UUID) -> LiveBudget? {
    live.first { $0.id == id }
  }

  /// The days of `span` some live trip covers, whatever its currency, each counted once however many trips cover it.
  public func tripDays(in span: DateSpan) -> Int {
    let trips = live.compactMap { budget -> DateSpan? in
      guard case .trip(let from, let through) = budget.record.period else { return nil }
      return DateSpan(start: max(from, span.start), end: min(through, span.end))
    }
    var days = 0
    var counted: LocalDate?
    for trip in trips.sorted(by: { $0.start < $1.start }) {
      var start = trip.start
      if let counted {
        guard let next = counted.adding(days: 1) else { break }
        start = max(start, next)
      }
      guard start <= trip.end else { continue }
      days += trip.end.days(since: start) + 1
      counted = trip.end
    }
    return days
  }

  /// Two devices can each create a trip or a monthly budget the other's would refuse; every device then picks the same one: Home, then the budget
  /// created first, then the lower id.
  static func precedes(_ first: LiveBudget, _ second: LiveBudget) -> Bool {
    if first.isHome != second.isHome { return first.isHome }
    if first.record.createdOn != second.record.createdOn { return first.record.createdOn < second.record.createdOn }
    return first.id.uuidString < second.id.uuidString
  }
}

/// The limit a budget's period is measured against. A monthly budget that reduces for trips (`BudgetRecord.reducesForTrips`) keeps its subscription
/// charges whole and shrinks the rest of its full limit by the share of the period's days a live trip covers, so a month mostly spent away is not measured
/// against a whole month's limit while rent paid from home still fits: `fixedMinor + (fullMinor − fixedMinor) × (days − tripDays) ÷ days`, halves up.
/// Every read that measures a period against its limit takes `minor` (`BudgetBook.limit(of:for:)`); a closed period keeps the limit its deposit record
/// froze.
public struct BudgetLimit: Sendable, Hashable {
  /// The limit in force on the period's last day (`LiveBudget.limitMinor(for:)`).
  public let fullMinor: Int64
  /// The period's subscription charges counted in the budget, in its currency, clamped to `0...fullMinor`; zero unless trips reduce the limit.
  public let fixedMinor: Int64
  /// The period's days a live trip covers; zero unless the budget reduces for trips.
  public let tripDays: Int
  public let days: Int
  public let minor: Int64

  init(fullMinor: Int64, fixedMinor: Int64 = 0, tripDays: Int, days: Int) {
    let reduces = tripDays > 0 && days > 0
    let fixed = reduces ? min(max(fixedMinor, 0), fullMinor) : 0
    self.fullMinor = fullMinor
    self.fixedMinor = fixed
    self.tripDays = tripDays
    self.days = days
    minor = reduces ? fixed + Int64(clamping: Exact.roundHalfUp(Int128(fullMinor - fixed) * Int128(days - tripDays), Int128(days))) : fullMinor
  }

  public var isReduced: Bool { tripDays > 0 }
}
