struct TurnStreamEmitter: Sendable {
  private var shown = false
  private var supersede = false

  mutating func relay(_ event: ReplyStreamEvent) -> [TurnStreamEvent] {
    switch event {
    case .delta(let text): show() + [.delta(text)]
    case .change(let change): show() + [.change(describeStreamedChange(index: change.index, element: change.element))]
    case .reset: reset()
    }
  }

  mutating func relay(_ events: [ReplyStreamEvent]) -> [TurnStreamEvent] {
    events.flatMap { relay($0) }
  }

  mutating func supersedeOnNextDelta() {
    supersede = shown
  }

  private mutating func show() -> [TurnStreamEvent] {
    let voided = supersede ? reset() : []
    shown = true
    return voided
  }

  private mutating func reset() -> [TurnStreamEvent] {
    supersede = false
    guard shown else { return [] }
    shown = false
    return [.reset]
  }
}
