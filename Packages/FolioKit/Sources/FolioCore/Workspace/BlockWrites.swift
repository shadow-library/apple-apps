import ShadowCore
import ShadowStore

/// Writes a page's edited blocks: only the fields that differ, so that two devices editing one page keep both edits.
public enum BlockWrites {
  /// Writes what `edited` changed since `base`, the tree it was read as. A text another device changed meanwhile, a block's own, a caption or a cell, is kept as a
  /// conflict before it is written over or removed with its block. Returns the versions of the written texts.
  @discardableResult
  public static func commit(_ edited: BlockTree, from base: BlockTree, at moment: EditMoment, in transaction: inout WriteTransaction) throws(FolioError) -> CommitReceipt {
    precondition(edited.page == base.page, "A commit writes one page")
    let patch = BlockPatch(from: base, to: edited)
    var written = CommitReceipt()
    guard !patch.isEmpty else { return written }
    for (id, entry) in patch.entries.sorted(by: { $0.key < $1.key }) {
      let reading = try BlockRecord.read(id, in: transaction)
      guard let after = entry.after else {
        guard let removed = reading.live else { continue }
        let seen = seen(id, edited, base, of: removed)
        for text in removed.versionedTexts { try keep(text, of: id, unlessSeen: seen, on: edited.page, at: moment, in: &transaction) }
        try BlockRecord.remove(id, seeing: seen, in: &transaction)
        continue
      }
      guard let stored = reading.entry?.record else {
        // A purged block's id is spent, and a record this build cannot read is left for one that can.
        guard case .absent = reading else { continue }
        let version = TextVersion().advanced(by: moment.device)
        let text = after.block.type.known?.hasText ?? true || !after.block.text.isEmpty ? BlockText(after.block.text, version: version) : nil
        try BlockRecord(
          id: id, place: BlockPlace(page: edited.page, parent: after.parent, rank: after.rank), type: after.block.type, text: text, attributes: after.block.attributes,
          isChecked: after.block.isChecked
        ).create(in: &transaction)
        written.versions[id] = text?.version
        continue
      }
      var record = stored
      let before = entry.before
      if before?.parent != after.parent || before?.rank != after.rank { record.place.move(to: edited.page, parent: after.parent, rank: after.rank) }
      if before?.block.type != after.block.type { record.type = after.block.type }
      if let old = before?.block.attributes {
        record.attributes = .merged(old, after.block.attributes, over: record.attributes)
      } else {
        record.attributes = after.block.attributes
      }
      if before?.block.isChecked != after.block.isChecked { record.isChecked = after.block.isChecked }
      let seen = seen(id, edited, base, of: stored)
      if before?.block.text != after.block.text, stored.text?.text != after.block.text {
        try keep(stored.versionedText(at: nil), of: id, unlessSeen: seen, on: edited.page, at: moment, in: &transaction)
        let version = stored.versions.text.joined(with: seen.text).advanced(by: moment.device)
        record.setText(after.block.text, at: nil, version: version)
        written.versions[id] = version
      }
      for place in BlockAttributes.changedPlaces(from: stored.attributes, to: record.attributes) {
        try keep(stored.versionedText(at: place), of: id, unlessSeen: seen, on: edited.page, at: moment, in: &transaction)
        let version = stored.attributeVersions[place].joined(with: seen.attributes[place]).advanced(by: moment.device)
        record.attributeVersions[place] = version
        written.attributeVersions[id, default: AttributeVersions()][place] = version
      }
      try record.put(in: &transaction)
    }
    try PageRecord.edit(edited.page, in: &transaction) { $0.touch(at: moment.millis) }
    return written
  }

  /// Which texts of a block the trees have read. One they say nothing about counts as seen the way it is now, unless its block was read without it.
  private static func seen(_ id: BlockID, _ edited: BlockTree, _ base: BlockTree, of stored: BlockRecord) -> BlockVersions {
    BlockVersions(
      text: edited.versions[id] ?? base.versions[id] ?? stored.versions.text,
      attributes: edited.attributeVersions[id] ?? base.attributeVersions[id] ?? (base.contains(id) ? AttributeVersions() : stored.attributeVersions))
  }

  private static func keep(
    _ text: VersionedText, of block: BlockID, unlessSeen seen: BlockVersions, on page: PageID, at moment: EditMoment, in transaction: inout WriteTransaction
  ) throws(FolioError) {
    guard !seen[text.place].covers(text.version), !text.text.isEmpty else { return }
    let id = LostTextTable.id(of: block, text)
    guard case .absent = try ConflictRecord.read(id, in: transaction) else { return }
    try ConflictRecord(id: id, page: page, block: block, place: text.place, text: text.text, keptAt: moment.millis).create(in: &transaction)
  }
}
