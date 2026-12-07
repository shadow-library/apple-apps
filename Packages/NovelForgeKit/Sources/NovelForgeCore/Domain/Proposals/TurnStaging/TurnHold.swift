import ShadowText

enum TurnHoldReason: String, CaseIterable, Sendable {
  case warnings
  case plannerSources = "planner_sources"
}

struct TurnHoldNote: Sendable, Equatable {
  let note: String
  let reason: TurnHoldReason
}

func turnHold(_ warnings: [String]) -> WriteHold {
  if warnings.isEmpty { return .none }
  return warnings.allSatisfy { $0.jsEquals(plannerOnlyWarning) } ? .writerRead : .turn
}

func turnHoldNote(_ hold: WriteHold) -> TurnHoldNote? {
  switch hold {
  case .none: nil
  case .turn: TurnHoldNote(note: heldForReviewNote, reason: .warnings)
  case .writerRead: TurnHoldNote(note: writerReadHeldNote, reason: .plannerSources)
  }
}
