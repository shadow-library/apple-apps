import Foundation
import ShadowCore

public enum ReminderQueryError: ShadowError, Equatable {
  case horizonOutOfRange(Int)
  case negativeLimit(Int)

  public var code: String {
    switch self {
    case .horizonOutOfRange: "accrue_reminder.horizon_out_of_range"
    case .negativeLimit: "accrue_reminder.negative_limit"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .horizonOutOfRange(let days): "A reminder window spans 1 to \(ReminderQuery.maximumHorizonDays) days, not \(days)."
    case .negativeLimit(let limit): "A reminder plan holds zero or more reminders, not \(limit)."
    }
  }
}

/// The window a plan covers, from `now` for `horizonDays` days, and how many reminders it keeps, the soonest first. `device` governs only while
/// the account has no zone, so the app restarts an observation when the device's zone changes.
public struct ReminderQuery: Sendable, Hashable {
  public static let defaultHorizonDays = 7
  public static let maximumHorizonDays = 31
  /// iOS keeps at most 64 pending local notification requests per app and drops the rest.
  public static let systemPendingLimit = 64

  public let horizonDays: Int
  public let limit: Int
  public let device: TimeZone

  public init(horizonDays: Int = defaultHorizonDays, limit: Int, device: TimeZone) throws(ReminderQueryError) {
    guard (1...Self.maximumHorizonDays).contains(horizonDays) else { throw .horizonOutOfRange(horizonDays) }
    guard limit >= 0 else { throw .negativeLimit(limit) }
    self.horizonDays = horizonDays
    self.limit = limit
    self.device = device
  }
}

/// What the app changes in its pending notification requests: requests to add, in fire order, and identifiers to remove. Only identifiers under
/// `Reminder.identifierPrefix` are ever removed, so the app's other requests are left alone.
public struct ReminderDiff: Sendable, Equatable {
  public let add: [Reminder]
  public let remove: [String]

  public var isEmpty: Bool { add.isEmpty && remove.isEmpty }
}

/// The reminders that fire after `now` and within the query's window, soonest first and at most `limit` of them. Each fires at `minuteOfDay` on its
/// reminder day in the account's zone; a time inside a spring-forward gap moves to the transition, and a repeated one takes the earlier instant.
public struct ReminderPlan: Sendable, Equatable {
  public static let minuteOfDay = 9 * 60

  public let reminders: [Reminder]
  /// Reminders inside the window left out by the limit.
  public let omitted: Int
  /// Cycles confirmed today or yesterday, whose reminders the app withdraws from those it has shown.
  public let settled: Set<ReminderOccurrence>
  /// When the plan next changes with no write: the soonest reminder's fire instant, the instant the next reminder beyond the window enters it, or the next
  /// midnight, whichever comes first.
  public let changesAt: Date

  public static func make(_ sources: ReminderSources, query: ReminderQuery, now: Date) -> ReminderPlan {
    let nowMillis = Int64((now.timeIntervalSince1970 * 1000).rounded(.down))
    let end = nowMillis + Int64(query.horizonDays) * millisPerDay
    let clock = sources.zone.clock(device: query.device)
    let candidates = sources.reminders.compactMap { reminder($0, clock: clock) }
    let inWindow = candidates.filter { $0.fireAtMillis > nowMillis && $0.fireAtMillis <= end }.sorted { ($0.fireAtMillis, $0.identifier) < ($1.fireAtMillis, $1.identifier) }
    let kept = Array(inWindow.prefix(query.limit))
    let entering = candidates.filter { $0.fireAtMillis > end }.map(\.fireAtMillis).min().map { $0 - (end - nowMillis) }
    let today = try? clock.localDate(at: nowMillis)
    let midnight = today?.adding(days: 1).flatMap { try? clock.startOfDay($0) }
    let changes = [kept.first?.fireAtMillis, entering, midnight].compactMap(\.self).min() ?? end
    let recently = today?.adding(days: -1).flatMap { try? clock.startOfDay($0) } ?? nowMillis
    return ReminderPlan(
      reminders: kept, omitted: inWindow.count - kept.count, settled: Set(sources.confirmed.filter { $0.atMillis >= recently }.map(\.occurrence)),
      changesAt: Date(timeIntervalSince1970: TimeInterval(changes) / 1000))
  }

  public var identifiers: Set<String> { Set(reminders.map(\.identifier)) }

  /// `pending` is every identifier the app has pending, its own other requests included.
  public func diff(against pending: Set<String>) -> ReminderDiff {
    let planned = identifiers
    return ReminderDiff(
      add: reminders.filter { !pending.contains($0.identifier) },
      remove: pending.filter { $0.hasPrefix(Reminder.identifierPrefix) && !planned.contains($0) }.sorted())
  }

  private static let millisPerDay: Int64 = 86_400_000

  private static func reminder(_ content: SubscriptionReminder, clock: DayClock) -> Reminder? {
    guard let day = content.dueOn.adding(days: -content.lead.days), let fire = try? clock.resolve(minuteOfDay: minuteOfDay, on: day) else { return nil }
    return Reminder(fireAtMillis: fire.instantMillis, content: content)
  }
}
