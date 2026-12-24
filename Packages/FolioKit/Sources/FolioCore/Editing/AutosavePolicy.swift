import Foundation

/// When an editor saves by itself: soon after the owner stops, and every few seconds while they do not.
public struct AutosavePolicy: Hashable, Sendable {
  public var pause: TimeInterval
  public var longestWait: TimeInterval

  public init(pause: TimeInterval = 1, longestWait: TimeInterval = 5) {
    self.pause = pause
    self.longestWait = longestWait
  }

  /// The instant to save at, given the last edit and the first one that is not stored.
  public func deadline(lastEdit: Date, firstUnsaved: Date) -> Date { min(lastEdit + pause, firstUnsaved + longestWait) }

  public func isDue(lastEdit: Date, firstUnsaved: Date, now: Date) -> Bool { now >= deadline(lastEdit: lastEdit, firstUnsaved: firstUnsaved) }
}

/// Follows one editor's unsaved edits for the policy.
public struct AutosaveClock: Hashable, Sendable {
  public let policy: AutosavePolicy
  private var lastEdit: Date?
  private var firstUnsaved: Date?
  private var heldUntil: Date?

  public init(_ policy: AutosavePolicy = AutosavePolicy()) {
    self.policy = policy
  }

  /// Call after every change with whether the editor is dirty. Undoing back to what is stored leaves nothing to save.
  public mutating func edited(isDirty: Bool, at now: Date) {
    lastEdit = isDirty ? now : nil
    firstUnsaved = isDirty ? firstUnsaved ?? now : nil
  }

  /// Call once a save is done, with whether more was edited meanwhile.
  public mutating func saved(isDirty: Bool, at now: Date) {
    heldUntil = nil
    firstUnsaved = isDirty ? now : nil
    lastEdit = isDirty ? lastEdit ?? now : nil
  }

  /// Call when a save failed: the next one waits, so that failing saves do not follow one another without end.
  public mutating func failed(at now: Date) { heldUntil = now + policy.longestWait }

  /// When to save next, or nil with nothing to save.
  public var deadline: Date? {
    guard let lastEdit, let firstUnsaved else { return nil }
    let due = policy.deadline(lastEdit: lastEdit, firstUnsaved: firstUnsaved)
    return heldUntil.map { max($0, due) } ?? due
  }
}
