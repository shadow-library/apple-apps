import Foundation
import ShadowStore

/// A seeded vault as steps at minutes of the account's days, written in the order they would have happened.
struct SeedTimeline: Sendable {
  typealias Write = @Sendable (EditMoment, inout WriteTransaction) throws -> Void

  private struct Step: Sendable {
    let date: LocalDate
    let minute: Int
    let write: Write
  }

  let clock: DayClock
  private var steps = [Step]()

  init(clock: DayClock) {
    self.clock = clock
  }

  mutating func at(_ date: LocalDate, _ minute: Int, _ write: @escaping Write) {
    steps.append(Step(date: date, minute: minute, write: write))
  }

  func write(in transaction: inout WriteTransaction) throws {
    let ordered = steps.enumerated().sorted { ($0.element.date, $0.element.minute, $0.offset) < ($1.element.date, $1.element.minute, $1.offset) }
    for (_, step) in ordered {
      let millis = try clock.resolve(minuteOfDay: step.minute, on: step.date).instantMillis
      try step.write(EditMoment(instantMillis: millis, today: step.date), &transaction)
    }
  }
}
