/// A value the owner just set, shown until the store has it, so that a control that is tapped quickly counts from what it shows.
nonisolated struct InFlight<Value: Equatable & Sendable>: Equatable, Sendable {
  private(set) var value: Value?
  private var writes = 0

  mutating func begin(_ value: Value) {
    self.value = value
    writes += 1
  }

  /// A write that was refused leaves what is stored.
  mutating func end(isRefused: Bool) {
    writes -= 1
    if isRefused { value = nil }
  }

  /// What is stored arrived, and with no write under way it is the truth again.
  mutating func arrived() {
    if writes == 0 { value = nil }
  }
}
