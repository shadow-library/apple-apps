/// The words of a title or a summary, which are saved a moment after they were typed while other devices may write them too. What the owner typed wins until it is
/// stored.
nonisolated struct FieldDraft: Equatable {
  private(set) var text: String
  private var stored: String
  private var saving: String?
  /// What the store announced while a save was running.
  private var heard: String?
  /// What a save wrote over, which the store can still announce once, late.
  private var replaced: String?

  init(_ stored: String = "") {
    text = stored
    self.stored = stored
  }

  /// Something typed is not in the store yet.
  var isUnsaved: Bool { text != stored }

  mutating func type(_ new: String) { text = new }

  /// What the store holds now. True when the shown words changed.
  @discardableResult
  mutating func hear(_ value: String) -> Bool {
    if value == replaced { return false }
    replaced = nil
    guard saving == nil else {
      heard = value
      return false
    }
    return take(value)
  }

  /// The words to write; nil when there is nothing to save or a save is running.
  mutating func beginSave() -> String? {
    guard saving == nil, isUnsaved else { return nil }
    saving = text
    return text
  }

  /// True when the shown words changed, since another device wrote the field after this save.
  @discardableResult
  mutating func endSave(succeeded: Bool) -> Bool {
    let (written, old, heard) = (saving, stored, heard)
    saving = nil
    self.heard = nil
    if succeeded, let written {
      stored = written
      replaced = old
    }
    guard let heard, heard != old else { return false }
    return take(heard)
  }

  private mutating func take(_ value: String) -> Bool {
    let wasUnsaved = isUnsaved
    stored = value
    guard !wasUnsaved, text != value else { return false }
    text = value
    return true
  }
}
