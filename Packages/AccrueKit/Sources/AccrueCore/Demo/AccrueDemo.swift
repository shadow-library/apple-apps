import Foundation
import ShadowAI
import ShadowCore
import ShadowStore

public enum AccrueDemoError: ShadowError {
  case store(StoreError)
  case clock(CalendarError)

  public var code: String {
    switch self {
    case .store(let error): error.code
    case .clock(let error): error.code
    }
  }

  public var errorDescription: String? {
    switch self {
    case .store(let error): error.errorDescription
    case .clock(let error): error.errorDescription
    }
  }
}

public enum AccrueDemo {
  /// How many days of the most recent history come before today, the sample trip's among them.
  static let days = 7

  public static let fallback = "This is the demo, so this answer comes from a script on this device rather than from a model."

  public static let demoLimitation = "This is the demo: the answer is scripted, and the sample data supports only rough patterns."

  /// A question holding one of these is answered about saving; none of them occurs in what the prompt carries around the question.
  static let savingPhrases = ["save more", "saving for", "cut down", "spend less"]

  /// `budget` is the one the saving answer suggests adjusting, the demo's own when nil.
  public static func insightRules(limitationNote: String = demoLimitation, budget: UUID? = nil) -> [DemoRule] {
    let replies = insightReplies(limitationNote: limitationNote, budget: budget ?? DemoMoney.mainID)
    return savingPhrases.map { DemoRule(DemoMatch(schema: InsightPrompt.schemaName, phrase: $0), replies: [.json(replies[1])]) }
      + [DemoRule(DemoMatch(schema: InsightPrompt.schemaName), replies: [.json(replies[0])])]
  }

  static func insightReplies(limitationNote: String = demoLimitation, budget: UUID = DemoMoney.mainID) -> [JSONValue] {
    [
      [
        "answer": "Groceries are the largest share of your spending, at close to half of a usual month. Every closed month ended within its limit.",
        "patterns": ["Groceries are bought in three larger shops a month.", "Meals out are smaller and steady."],
        "suggestions": [["kind": "review_category", "targetId": "groceries", "text": "Look at which of the three monthly shops could be smaller."]],
        "limitationNote": .string(limitationNote),
      ],
      [
        "answer": "Shopping and meals out have the most room: together they are about a quarter of a usual month, while bills and transport barely move.",
        "patterns": ["Shopping is one larger purchase a month."],
        "suggestions": [
          [
            "kind": "adjust_budget", "targetId": .string(budget.lowercasedString),
            "text": "A slightly lower monthly limit would put more into savings when each month closes.",
          ]
        ],
        "limitationNote": .string(limitationNote),
      ],
    ]
  }

  public static func isSeeded(_ store: VaultStore) async throws(AccrueDemoError) -> Bool {
    do {
      return try await store.read { transaction in try AccountSettingsRecord.read(key: .accountSettings, in: transaction) != .absent }
    } catch {
      throw .store(error)
    }
  }

  /// Writes the sample months into an empty vault in one write; an account already set up is left alone.
  public static func seed(_ store: VaultStore, now: Date, zone: TimeZone, currency: CurrencyCode) async throws(AccrueDemoError) {
    guard try await !isSeeded(store) else { return }
    let timeline: SeedTimeline
    do throws(CalendarError) {
      timeline = try plan(now: now, clock: DayClock(timeZone: zone), currency: currency)
    } catch {
      throw .clock(error)
    }
    do {
      try await store.write { transaction in try timeline.write(in: &transaction) }
    } catch {
      throw .store(error)
    }
  }

  private static func plan(now: Date, clock: DayClock, currency: CurrencyCode) throws(CalendarError) -> SeedTimeline {
    guard let millis = Int64(exactly: (now.timeIntervalSince1970 * 1000).rounded(.down)) else { throw .dateOutOfRange }
    let today = try clock.localDate(at: millis)
    guard let first = today.adding(days: -days) else { throw .dateOutOfRange }
    return try DemoMoney(first: first, main: currency).timeline(clock: clock, today: today)
  }
}
