extension QuestLogState {
  public func readsAsNotDone(for strictness: Strictness) -> Bool {
    self == .missed && strictness == .optional
  }
}
