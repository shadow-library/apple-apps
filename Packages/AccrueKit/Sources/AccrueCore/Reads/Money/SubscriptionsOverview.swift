import Foundation

public enum SubscriptionDueState: String, Sendable, CaseIterable {
  case none
  case upcoming
  case due
  case overdue
}

extension SubscriptionReminderLead {
  public var days: Int {
    switch self {
    case .onDay: 0
    case .oneDay: 1
    case .twoDays: 2
    case .threeDays: 3
    case .oneWeek: 7
    }
  }
}

public struct SubscriptionStanding: Sendable, Equatable {
  public static let defaultUpcomingWindowDays = 7

  public let subscription: SubscriptionRecord
  public let nextDue: LocalDate
  public let lastConfirmed: LocalDate?
  public let daysUntilDue: Int
  public let dueState: SubscriptionDueState
  /// The days before the due date a renewal counts as upcoming: the reminder's lead when a reminder is on and its lead is known, else seven.
  public let upcomingWindowDays: Int
  /// The day the reminder fires, for an active subscription with a reminder on whose cycle is not yet confirmed.
  public let reminderOn: LocalDate?
  public let monthlyEquivalent: MoneyAmount

  init(_ subscription: SubscriptionRecord, schedule: SubscriptionSchedule, today: LocalDate) throws(FinanceError) {
    self.subscription = subscription
    nextDue = schedule.nextDue
    lastConfirmed = schedule.lastConfirmed
    daysUntilDue = schedule.nextDue.days(since: today)
    let lead = subscription.reminderEnabled ? subscription.reminderLead.known?.days : nil
    upcomingWindowDays = lead ?? Self.defaultUpcomingWindowDays
    let confirmed = schedule.lastConfirmed.map { $0 >= schedule.nextDue } ?? false
    dueState = Self.dueState(active: subscription.active, confirmed: confirmed, daysUntilDue: daysUntilDue, window: upcomingWindowDays)
    reminderOn = subscription.active && !confirmed ? lead.flatMap { schedule.nextDue.adding(days: -$0) } : nil
    monthlyEquivalent = try subscription.monthlyEquivalent()
  }

  static func dueState(active: Bool, confirmed: Bool, daysUntilDue: Int, window: Int) -> SubscriptionDueState {
    guard active, !confirmed else { return .none }
    if daysUntilDue < 0 { return .overdue }
    if daysUntilDue == 0 { return .due }
    return daysUntilDue <= window ? .upcoming : .none
  }
}

/// One of an active subscription's charges within the coming 30 days.
public struct UpcomingCharge: Sendable, Hashable {
  public let subscription: UUID
  public let dueOn: LocalDate
  public let amount: MoneyAmount
}

public struct SubscriptionCollision: Sendable, Hashable {
  public let date: LocalDate
  public let subscriptions: [UUID]
  /// What the day charges, one total per currency, in the budgets' order.
  public let totals: [MoneyAmount]
}

/// The active subscriptions in one currency.
public struct SubscriptionTotals: Sendable, Hashable, Identifiable {
  public let currency: CurrencyCode
  public let activeCount: Int
  public let monthlyMinor: Int64
  public let yearlyMinor: Int64
  /// The one that needs the owner next.
  public let highlight: SubscriptionHighlight?

  public var id: CurrencyCode { currency }

  static func none(in currency: CurrencyCode) -> SubscriptionTotals {
    SubscriptionTotals(currency: currency, activeCount: 0, monthlyMinor: 0, yearlyMinor: 0, highlight: nil)
  }
}

public enum SubscriptionHighlight: Sendable, Hashable {
  case overdue(subscription: UUID, dueOn: LocalDate, count: Int)
  case next(subscription: UUID, dueOn: LocalDate)
}

public struct SubscriptionsOverview: Sendable, Equatable {
  public static let upcomingWindowDays = 30

  /// Every subscription, active or not, by next due date.
  public let items: [SubscriptionStanding]
  /// One per currency an active subscription charges in, in the budgets' order.
  public let totals: [SubscriptionTotals]
  public let upcoming: [UpcomingCharge]
  public let collisions: [SubscriptionCollision]
  /// Subscriptions whose terms this version cannot read (a frequency from a newer app), left out of everything else.
  public let unreadable: Int

  public static func make(_ book: MoneyBook, budgets: Budgets, today: LocalDate) throws(FinanceError) -> SubscriptionsOverview {
    var items = [SubscriptionStanding]()
    var unreadable = 0
    for subscription in book.subscriptions {
      do throws(FinanceError) {
        let schedule = try SubscriptionSchedule(subscription: subscription, confirmations: book.confirmations)
        items.append(try SubscriptionStanding(subscription, schedule: schedule, today: today))
      } catch {
        if error == .overflow { throw error }
        unreadable += 1
      }
    }
    items.sort { ($0.nextDue, $0.subscription.id.uuidString) < ($1.nextDue, $1.subscription.id.uuidString) }
    let active = items.filter(\.subscription.active)
    var upcoming = [UpcomingCharge]()
    for standing in active { upcoming += try charges(of: standing, today: today) }
    upcoming.sort { ($0.dueOn, $0.subscription.uuidString) < ($1.dueOn, $1.subscription.uuidString) }
    return SubscriptionsOverview(
      items: items, totals: try totals(active, budgets: budgets, today: today), upcoming: upcoming, collisions: try collisions(upcoming, budgets: budgets),
      unreadable: unreadable + book.unreadable)
  }

  /// Every cycle due in the window; one overdue is not among them, but the ones after it are.
  private static func charges(of standing: SubscriptionStanding, today: LocalDate) throws(FinanceError) -> [UpcomingCharge] {
    let subscription = standing.subscription
    let terms = try BillingTerms(subscription)
    var charges = [UpcomingCharge]()
    var due = standing.nextDue
    while due.days(since: today) <= upcomingWindowDays {
      if due >= today {
        charges.append(
          UpcomingCharge(subscription: subscription.id, dueOn: due, amount: MoneyAmount(amountMinor: subscription.amountMinor, currency: subscription.currency)))
      }
      due = try terms.nextDueDate(after: due)
    }
    return charges
  }

  private static func totals(_ active: [SubscriptionStanding], budgets: Budgets, today: LocalDate) throws(FinanceError) -> [SubscriptionTotals] {
    try budgets.ordered(active.map(\.subscription.currency)).map { currency throws(FinanceError) in
      let own = active.filter { $0.subscription.currency == currency }
      let monthly = try MoneyAmount.sum(own.map(\.monthlyEquivalent), in: currency).amountMinor
      return SubscriptionTotals(
        currency: currency, activeCount: own.count, monthlyMinor: monthly, yearlyMinor: try MoneyAmount.checked(monthly.multipliedReportingOverflow(by: 12)),
        highlight: highlight(own, today: today))
    }
  }

  private static func collisions(_ upcoming: [UpcomingCharge], budgets: Budgets) throws(FinanceError) -> [SubscriptionCollision] {
    let byDate = Dictionary(grouping: upcoming, by: \.dueOn).filter { $0.value.count > 1 }
    return try byDate.sorted { $0.key < $1.key }.map { date, charges throws(FinanceError) in
      SubscriptionCollision(
        date: date, subscriptions: charges.map(\.subscription),
        totals: try budgets.ordered(charges.map(\.amount.currency)).map { currency throws(FinanceError) in
          try MoneyAmount.sum(charges.map(\.amount).filter { $0.currency == currency }, in: currency)
        })
    }
  }

  private static func highlight(_ active: [SubscriptionStanding], today: LocalDate) -> SubscriptionHighlight? {
    let overdue = active.filter { $0.dueState == .overdue }
    if let oldest = overdue.first { return .overdue(subscription: oldest.subscription.id, dueOn: oldest.nextDue, count: overdue.count) }
    let next = active.first { standing in standing.nextDue >= today && !(standing.lastConfirmed.map { $0 >= standing.nextDue } ?? false) }
    return next.map { .next(subscription: $0.subscription.id, dueOn: $0.nextDue) }
  }
}
