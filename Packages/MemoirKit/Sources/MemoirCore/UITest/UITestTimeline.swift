import Foundation
import ShadowCore
import ShadowStore
import Synchronization

/// Every id a scenario writes, derived from its name: records by purpose and key, commands by their place in the seed, so two seeds write the same log.
final class UITestIDs: Sendable {
  static let domain = "com.shadow.library.memoircore.uitest"

  let scenario: String
  private let issued = Mutex(0)

  init(scenario: String) {
    self.scenario = scenario
  }

  static func record(_ purpose: MemoirUITestRecord, _ key: String, in scenario: String) -> UUID {
    derivedID("\(domain).\(purpose.rawValue)", "\(scenario).\(key)")
  }

  func record(_ purpose: MemoirUITestRecord, _ key: String) -> UUID {
    Self.record(purpose, key, in: scenario)
  }

  /// A version 7 id at the command's instant whose remaining bits come from the scenario and the command's place in the seed.
  func command(at date: Date) -> UUID {
    let index = issued.withLock { count in
      defer { count += 1 }
      return count
    }
    var bits = DerivedBits(domain: "\(Self.domain).command", name: "\(scenario).\(index)")
    return UUID.v7(at: date, using: &bits)
  }
}

private struct DerivedBits: RandomNumberGenerator {
  let domain: String
  let name: String
  private var drawn = 0

  init(domain: String, name: String) {
    self.domain = domain
    self.name = name
  }

  mutating func next() -> UInt64 {
    let id = derivedID(domain, "\(name).\(drawn)")
    drawn += 1
    return withUnsafeBytes(of: id.uuid) { $0.loadUnaligned(as: UInt64.self) }
  }
}

/// Where a step of the seed happens: the account's day, the instant of its minute in the account's zone and an issuer stamping commands at it.
struct UITestMoment: Sendable {
  let date: LocalDate
  let millis: Int64
  let issuer: CommandIssuer
}

/// The seed as steps at minutes of the account's days, written in the order they would have happened, as `SampleWeek` writes the demo.
struct UITestTimeline: Sendable {
  typealias Write = @Sendable (UITestMoment, inout WriteTransaction) throws -> Void

  private struct Step: Sendable {
    let date: LocalDate
    let minute: Int
    let write: Write
  }

  let clock: IssueClock
  let ids: UITestIDs
  private var steps = [Step]()

  init(clock: IssueClock, ids: UITestIDs) {
    self.clock = clock
    self.ids = ids
  }

  mutating func at(_ date: LocalDate, _ minute: Int, _ write: @escaping Write) {
    steps.append(Step(date: date, minute: minute, write: write))
  }

  func millis(_ date: LocalDate, _ minute: Int) throws(CalendarError) -> Int64 {
    try clock.resolve(minuteOfDay: minute, on: date).instantMillis
  }

  func write(in transaction: inout WriteTransaction) throws {
    let ordered = steps.enumerated().sorted { ($0.element.date, $0.element.minute, $0.offset) < ($1.element.date, $1.element.minute, $1.offset) }
    let ids = ids
    for entry in ordered {
      let millis = try millis(entry.element.date, entry.element.minute)
      let instant = Date(timeIntervalSince1970: Double(millis) / 1000)
      let issuer = CommandIssuer(clock: clock, wallClock: { instant }, commandID: { ids.command(at: $0) })
      try entry.element.write(UITestMoment(date: entry.element.date, millis: millis, issuer: issuer), &transaction)
    }
  }
}
