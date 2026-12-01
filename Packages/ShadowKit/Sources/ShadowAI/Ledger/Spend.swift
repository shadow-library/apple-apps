import Foundation

public struct SpendLimits: Sendable, Equatable, Codable {
  public var daily: Cost?
  public var monthly: Cost?

  public init(daily: Cost? = nil, monthly: Cost? = nil) {
    self.daily = daily
    self.monthly = monthly
  }
}

public struct SpendSummary: Sendable, Equatable {
  /// What a call still waiting for its price is assumed to cost: the mean of this month's priced calls, else of every earlier priced call, else nothing.
  /// A call priced at zero (one that failed before it was billed) says nothing about what a call costs, so it is left out of the mean.
  public enum EstimateBasis: Sendable, Equatable {
    case thisMonth
    case earlierMonths
    case nothingPriced
  }

  public let today: Cost
  public let month: Cost
  /// Includes calls that were begun but never finished.
  public let pendingCalls: Int
  public let pendingToday: Int
  public let pendingCallEstimate: Cost
  public let estimateBasis: EstimateBasis

  public init(
    today: Cost, month: Cost, pendingCalls: Int, pendingToday: Int = 0, pendingCallEstimate: Cost = .zero, estimateBasis: EstimateBasis = .nothingPriced
  ) {
    self.today = today
    self.month = month
    self.pendingCalls = pendingCalls
    self.pendingToday = pendingToday
    self.pendingCallEstimate = pendingCallEstimate
    self.estimateBasis = estimateBasis
  }

  public var estimatedToday: Cost { Spend.adding(pendingToday, of: pendingCallEstimate, to: today) }

  public var estimatedMonth: Cost { Spend.adding(pendingCalls, of: pendingCallEstimate, to: month) }
}

public enum SpendDecision: Sendable, Equatable {
  case allowed
  case dailyLimitReached(spent: Cost, limit: Cost)
  case monthlyLimitReached(spent: Cost, limit: Cost)
}

public enum Spend {
  public static func summary(of entries: [ModelCallEntry], now: Date, calendar: Calendar) -> SpendSummary {
    var tally = SpendTally()
    for entry in entries {
      let started = Date(timeIntervalSince1970: Double(entry.startedMillis) / 1_000)
      tally.add(
        entry.costSource == .pending ? nil : entry.cost ?? .zero, inMonth: calendar.isDate(started, equalTo: now, toGranularity: .month),
        isToday: calendar.isDate(started, inSameDayAs: now))
    }
    return tally.summary
  }

  /// Calls still waiting for their price count at `SpendSummary.pendingCallEstimate`, since a cap that read them as free could be passed unboundedly.
  public static func decision(for summary: SpendSummary, limits: SpendLimits) -> SpendDecision {
    let (today, month) = (summary.estimatedToday, summary.estimatedMonth)
    if let limit = limits.monthly, month >= limit { return .monthlyLimitReached(spent: month, limit: limit) }
    if let limit = limits.daily, today >= limit { return .dailyLimitReached(spent: today, limit: limit) }
    return .allowed
  }

  static func adding(_ count: Int, of each: Cost, to total: Cost) -> Cost {
    let (product, overflow) = each.nanoUSD.multipliedReportingOverflow(by: Int64(clamping: count))
    return saturatingSum(total, Cost(nanoUSD: overflow ? Int64.max : product))
  }

  static func saturatingSum(_ lhs: Cost, _ rhs: Cost) -> Cost {
    let (sum, overflow) = lhs.nanoUSD.addingReportingOverflow(rhs.nanoUSD)
    return Cost(nanoUSD: overflow ? Int64.max : sum)
  }
}

struct SpendTally {
  private struct PricedCalls {
    var total = Cost.zero
    var count: Int64 = 0

    var mean: Cost? { count == 0 ? nil : Cost(nanoUSD: total.nanoUSD / count) }

    mutating func add(_ cost: Cost) {
      total = Spend.saturatingSum(total, cost)
      count += 1
    }
  }

  private var today = Cost.zero
  private var month = Cost.zero
  private var pending = 0
  private var pendingToday = 0
  private var pricedThisMonth = PricedCalls()
  private var pricedEver = PricedCalls()

  /// `cost` nil is a call still waiting for its price; a call outside the month counts only toward the estimate.
  mutating func add(_ cost: Cost?, inMonth: Bool, isToday: Bool) {
    guard let cost else {
      guard inMonth else { return }
      pending += 1
      if isToday { pendingToday += 1 }
      return
    }
    let priced = Cost(nanoUSD: max(cost.nanoUSD, 0))
    if priced > .zero {
      pricedEver.add(priced)
      if inMonth { pricedThisMonth.add(priced) }
    }
    guard inMonth else { return }
    month = Spend.saturatingSum(month, priced)
    if isToday { today = Spend.saturatingSum(today, priced) }
  }

  var summary: SpendSummary {
    let (estimate, basis): (Cost, SpendSummary.EstimateBasis) =
      if let mean = pricedThisMonth.mean { (mean, .thisMonth) } else if let mean = pricedEver.mean { (mean, .earlierMonths) } else { (.zero, .nothingPriced) }
    return SpendSummary(today: today, month: month, pendingCalls: pending, pendingToday: pendingToday, pendingCallEstimate: estimate, estimateBasis: basis)
  }
}
