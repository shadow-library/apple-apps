import ShadowCore
import ShadowStore

/// Writes a page's edited blocks: only the fields that differ, so that two devices editing one page keep both edits.
public enum BlockWrites {
  /// Writes what `edited` changed since `base`, the tree it was read as. A text another device changed meanwhile is kept as a conflict before it is written over
  /// or removed with its block. Returns the versions of the written texts.
  @discardableResult
  public static func commit(_ edited: BlockTree, from base: BlockTree, at moment: EditMoment, in transaction: inout WriteTransaction) throws(FolioError) -> [BlockID: TextVersion] {
    precondition(edited.page == base.page, "A commit writes one page")
    let patch = BlockPatch(from: base, to: edited)
    guard !patch.isEmpty else { return [:] }
    var written = [BlockID: TextVersion]()
    for (id, entry) in patch.entries.sorted(by: { $0.key < $1.key }) {
      let reading = try BlockRecord.read(id, in: transaction)
      guard let after = entry.after else {
        guard let removed = reading.live else { continue }
        let seen = edited.versions[id] ?? base.versions[id] ?? removed.text?.version ?? TextVersion()
        if let lost = removed.text, !seen.covers(lost.version), !lost.text.isEmpty { try keep(lost, of: id, on: edited.page, at: moment, in: &transaction) }
        try BlockRecord.remove(id, seeing: seen, in: &transaction)
        continue
      }
      let place = BlockPlace(page: edited.page, parent: after.parent, rank: after.rank)
      guard let stored = reading.entry else {
        // A purged block's id is spent, and a record this build cannot read is left for one that can.
        guard case .absent = reading else { continue }
        let version = TextVersion().advanced(by: moment.device)
        let text = after.block.type.known?.hasText ?? true || !after.block.text.isEmpty ? BlockText(after.block.text, version: version) : nil
        try BlockRecord(id: id, place: place, type: after.block.type, text: text, attributes: after.block.attributes, isChecked: after.block.isChecked).create(in: &transaction)
        written[id] = text?.version
        continue
      }
      var record = stored.record
      let before = entry.before
      if before?.parent != after.parent || before?.rank != after.rank { record.place = place }
      if before?.block.type != after.block.type { record.type = after.block.type }
      if let old = before?.block.attributes {
        record.attributes = .merged(old, after.block.attributes, over: record.attributes)
      } else {
        record.attributes = after.block.attributes
      }
      if before?.block.isChecked != after.block.isChecked { record.isChecked = after.block.isChecked }
      if before?.block.text != after.block.text, stored.record.text?.text != after.block.text {
        let current = stored.record.text?.version ?? TextVersion()
        let seen = edited.versions[id] ?? base.versions[id] ?? current
        if let lost = stored.record.text, !seen.covers(current), !lost.text.isEmpty { try keep(lost, of: id, on: edited.page, at: moment, in: &transaction) }
        let version = current.joined(with: seen).advanced(by: moment.device)
        record.text = BlockText(after.block.text, version: version)
        written[id] = version
      }
      try record.put(in: &transaction)
    }
    try PageRecord.edit(edited.page, in: &transaction) { $0.touch(at: moment.millis) }
    return written
  }

  static func keep(_ lost: BlockText, of block: BlockID, on page: PageID, at moment: EditMoment, in transaction: inout WriteTransaction) throws(FolioError) {
    let id = LostTextTable.id(of: block, lost)
    guard case .absent = try ConflictRecord.read(id, in: transaction) else { return }
    try ConflictRecord(id: id, page: page, block: block, text: lost.text, keptAt: moment.millis).create(in: &transaction)
  }
}
