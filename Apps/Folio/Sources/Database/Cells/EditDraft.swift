/// What the owner makes of a value that can change elsewhere while it is edited. It follows that value until something is changed here, so that what was left alone
/// is never written over a newer one.
nonisolated struct EditDraft<Value: Equatable>: Equatable {
  var value: Value
  private var start: Value

  init(_ stored: Value, typed: Value? = nil) {
    start = stored
    value = typed ?? stored
  }

  var isChanged: Bool { value != start }

  mutating func follow(_ stored: Value) {
    guard !isChanged || value == stored else { return }
    self = EditDraft(stored)
  }
}
