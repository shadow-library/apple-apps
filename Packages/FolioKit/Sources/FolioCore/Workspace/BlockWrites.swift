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
    let entries = patch.entries.sorted { $0.key < $1.key }
    for (id, entry) in entries {
      let (stored, reading) = try stored(id, in: transaction)
      guard var after = entry.after else {
        guard let removed = reading.live else { continue }
        let seen = seen(id, edited, base, of: removed)
        for text in removed.versionedTexts { try keep(text, of: stored, unlessSeen: seen, on: edited.page, at: moment, in: &transaction) }
        try BlockRecord.remove(stored, seeing: seen, in: &transaction)
        continue
      }
      if let parent = after.parent { after.parent = try Self.stored(parent, in: transaction).id }
      guard var record = reading.entry?.record else {
        // A record this build cannot read is left for one that can.
        if case .unreadable = reading { continue }
        let seen = BlockVersions(
          text: edited.versions[id] ?? base.versions[id] ?? TextVersion(), attributes: edited.attributeVersions[id] ?? base.attributeVersions[id] ?? AttributeVersions())
        let version = seen.text.advanced(by: moment.device)
        let text = after.block.type.known?.hasText ?? true || !after.block.text.isEmpty ? BlockText(after.block.text, version: version) : nil
        var made = BlockRecord(
          id: stored, place: BlockPlace(page: edited.page, parent: after.parent, rank: after.rank), type: after.block.type, text: text,
          attributes: after.block.attributes, isChecked: after.block.isChecked)
        made.attributeVersions = seen.attributes
        for place in entry.before.map({ BlockAttributes.changedPlaces(from: $0.block.attributes, to: after.block.attributes) }) ?? [] {
          made.attributeVersions[place] = seen.attributes[place].advanced(by: moment.device)
        }
        try made.create(in: &transaction)
        written.versions[id] = text?.version
        if entry.before != nil { written.attributeVersions[id] = made.attributeVersions }
        continue
      }
      let held = record
      let before = entry.before
      if before?.parent != entry.after?.parent || before?.rank != after.rank { record.place.move(to: edited.page, parent: after.parent, rank: after.rank) }
      if before?.block.type != after.block.type { record.type = after.block.type }
      if let old = before?.block.attributes {
        record.attributes = .merged(old, after.block.attributes, over: record.attributes)
      } else {
        record.attributes = after.block.attributes
      }
      if before?.block.isChecked != after.block.isChecked { record.isChecked = after.block.isChecked }
      let seen = seen(id, edited, base, of: held)
      if before?.block.text != after.block.text, held.text?.text != after.block.text {
        try keep(held.versionedText(at: nil), of: stored, unlessSeen: seen, on: edited.page, at: moment, in: &transaction)
        let version = held.versions.text.joined(with: seen.text).advanced(by: moment.device)
        record.setText(after.block.text, at: nil, version: version)
        written.versions[id] = version
      }
      for place in BlockAttributes.changedPlaces(from: held.attributes, to: record.attributes) {
        try keep(held.versionedText(at: place), of: stored, unlessSeen: seen, on: edited.page, at: moment, in: &transaction)
        let version = held.attributeVersions[place].joined(with: seen.attributes[place]).advanced(by: moment.device)
        record.attributeVersions[place] = version
        written.attributeVersions[id, default: AttributeVersions()][place] = version
      }
      try record.put(in: &transaction)
    }
    try PageRecord.edit(edited.page, in: &transaction) { $0.touch(at: moment.millis) }
    return written
  }

  /// While another device deletes a page, the ids of its blocks are spent before the page is gone. What is written into one meanwhile goes on under another id, which
  /// each later write finds again.
  static func renewed(_ id: BlockID) -> BlockID { BlockID(derivedID("\(FolioCore.identifier).renewed-block", id.text)) }

  private static func stored(_ id: BlockID, in transaction: borrowing WriteTransaction) throws(FolioError) -> (id: BlockID, reading: FolioReading<BlockRecord>) {
    var (id, reading) = (id, try BlockRecord.read(id, in: transaction))
    while case .purged = reading {
      id = renewed(id)
      reading = try BlockRecord.read(id, in: transaction)
    }
    return (id, reading)
  }

  /// Which texts of a block the trees have read. One they say nothing about counts as seen the way it is now, unless its block was read without it.
  private static func seen(_ id: BlockID, _ edited: BlockTree, _ base: BlockTree, of stored: BlockRecord) -> BlockVersions {
    BlockVersions(
      text: edited.versions[id] ?? base.versions[id] ?? stored.versions.text,
      attributes: edited.attributeVersions[id] ?? base.attributeVersions[id] ?? (base.contains(id) ? AttributeVersions() : stored.attributeVersions))
  }

  static func keep(
    _ text: VersionedText, of block: BlockID, unlessSeen seen: BlockVersions, on page: PageID, at moment: EditMoment, in transaction: inout WriteTransaction
  ) throws(FolioError) {
    guard !seen[text.place].covers(text.version), !text.text.isEmpty else { return }
    let id = LostTextTable.id(of: block, text)
    guard case .absent = try ConflictRecord.read(id, in: transaction) else { return }
    try ConflictRecord(id: id, page: page, block: block, place: text.place, text: text.text, keptAt: moment.millis).create(in: &transaction)
  }
}
