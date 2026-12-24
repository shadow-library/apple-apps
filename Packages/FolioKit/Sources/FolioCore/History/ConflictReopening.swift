import ShadowCore
import ShadowStore

extension ConflictItem {
  /// Whether `ConflictWrites.reopen` can take a choice back. Keeping both loses nothing, so there is nothing to take back.
  public func canReopen(after choice: ConflictChoice) -> Bool {
    switch choice {
    case .keepCurrent: true
    case .useKept: type.map { BlockRecord.holdsText($0, at: place) } ?? true
    case .keepBoth: false
    }
  }
}

extension ConflictWrites {
  /// Takes back settling conflicts, given as the list showed them before: each asks for a choice again, and a block that says the kept text since then says what it
  /// said before. One typed in meanwhile stays as it is. Returns how many ask again.
  @discardableResult
  public func reopen(_ items: [ConflictItem]) async throws(FolioError) -> Int {
    try await workspace.write { moment, transaction in
      var touched = Set<PageID>()
      var reopened = 0
      for item in items {
        guard let conflict = try ConflictRecord.read(item.id, in: transaction).entry, conflict.isRemoved else { continue }
        if var block = try BlockRecord.read(item.block, in: transaction).live, conflict.record.isSettled(by: block) {
          if let current = item.current {
            block.setText(current, at: item.place, version: block.versions[item.place].advanced(by: moment.device))
            try block.save(in: &transaction)
          } else {
            try BlockRecord.remove(block.id, seeing: block.versions, in: &transaction)
          }
          touched.insert(block.place.page)
        }
        try ConflictRecord.restore(item.id, in: &transaction)
        reopened += 1
      }
      for page in touched.sorted() where try PageRecord.read(page, in: transaction).entry != nil { try PageRecord.edit(page, in: &transaction) { $0.touch(at: moment.millis) } }
      return reopened
    }
  }
}
