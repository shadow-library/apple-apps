import Foundation
import ShadowCore
import ShadowStore

public enum ConflictChoice: Hashable, Sendable, CaseIterable {
  /// The block stays as it is, removed if it was removed.
  case keepCurrent
  /// The kept text takes its place again, and its block is put back if it was removed; so is a cell's column. A block that holds no such text any more stays, and the
  /// kept text goes after it.
  case useKept
  /// The kept text becomes a block of its own right after, or after the table when it is a cell's.
  case keepBoth
}

/// Settles conflicts, on every device once it syncs. What is written depends on the conflict alone and not on the device, so two devices settling one the same way
/// write the same.
public struct ConflictWrites: Sendable {
  let workspace: FolioWorkspace

  public init(_ workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  /// Returns how many were settled now; one another device settled already is passed over. Throws `pageLocked`, and settles none, when a choice would change a
  /// locked page.
  @discardableResult
  public func resolve(_ conflicts: [ConflictID], _ choice: ConflictChoice) async throws(FolioError) -> Int {
    try await workspace.write { moment, transaction in
      var trees = [PageID: BlockTree]()
      var touched = Set<PageID>()
      var settled = 0
      for id in conflicts {
        guard let conflict = try ConflictRecord.read(id, in: transaction).live else { continue }
        let block = try BlockRecord.read(conflict.block, in: transaction).entry
        let page = block?.record.place.page ?? conflict.page
        // With the page deleted for good there is nowhere left to put a text.
        if choice != .keepCurrent, try PageRecord.read(page, in: transaction) != .purged {
          try PageWrites.requireUnlocked(page, in: transaction)
          var tree = try trees[page] ?? IndexReads(transaction).blocks(of: page)
          if choice == .useKept, let block, BlockRecord.holdsText(block.record.type, at: conflict.place) {
            try Self.use(conflict, in: block.record, in: &transaction)
          } else {
            try Self.add(conflict, after: block, to: &tree, in: &transaction)
          }
          trees[page] = tree
          touched.insert(page)
        }
        try ConflictRecord.remove(id, in: &transaction)
        settled += 1
      }
      for page in touched.sorted() { try PageRecord.edit(page, in: &transaction) { $0.touch(at: moment.millis) } }
      return settled
    }
  }

  /// Counts in a text's version as a device of its own would, so that every device settling the conflict writes the same version, and one that covers the text it
  /// was written over.
  private static func mark(_ conflict: ConflictRecord) -> String { String(conflict.id.text.suffix(12)) }

  private static func use(_ conflict: ConflictRecord, in block: BlockRecord, in transaction: inout WriteTransaction) throws(FolioError) {
    var block = block
    if block.text(at: conflict.place) != conflict.text {
      block.setText(conflict.text, at: conflict.place, version: block.versions[conflict.place].advanced(by: mark(conflict)))
    }
    try block.put(in: &transaction)
  }

  private static func add(_ conflict: ConflictRecord, after original: FolioEntry<BlockRecord>?, to tree: inout BlockTree, in transaction: inout WriteTransaction) throws(FolioError)
  {
    let id = BlockID(derivedID("\(FolioCore.identifier).kept-block", conflict.id.text))
    // The other device that kept both has made it already.
    guard case .absent = try BlockRecord.read(id, in: transaction) else { return }
    let record = original?.record
    let type = conflict.place == nil ? record?.type.known.flatMap { $0.hasText ? $0 : nil } : nil
    let attributes = type == nil ? BlockAttributes() : record?.attributes ?? BlockAttributes()
    let before = tree.placed
    tree.insert([BlockBranch(Block(id: id, type ?? .paragraph, conflict.text, attributes: attributes))], at: position(after: try outermost(record, in: transaction), in: tree))
    guard let entry = tree.placed[id] else { return }
    try BlockRecord(
      id: id, place: BlockPlace(page: tree.page, parent: entry.parent, rank: entry.rank), type: .known(entry.block.type.known ?? .paragraph),
      text: BlockText(conflict.text, version: TextVersion([mark(conflict): 1])), attributes: attributes
    ).create(in: &transaction)
    for (sibling, old) in before {
      guard let rank = tree.placed[sibling]?.rank, rank != old.rank else { continue }
      try BlockRecord.edit(sibling, in: &transaction) { $0.place.rank = rank }
    }
  }

  /// The table of a row, which nothing but rows can be put into.
  private static func outermost(_ record: BlockRecord?, in transaction: borrowing WriteTransaction) throws(FolioError) -> BlockRecord? {
    guard let record, record.type == .tableRow, let parent = record.place.parent, let table = try BlockRecord.read(parent, in: transaction).entry?.record,
      table.type == .table, table.place.page == record.place.page
    else { return record }
    return table
  }

  /// Right after the block, or where it was before it was removed.
  private static func position(after record: BlockRecord?, in tree: BlockTree) -> BlockPosition {
    guard let record else { return BlockPosition(index: tree.roots.count) }
    if let position = tree.position(of: record.id) { return BlockPosition(parent: position.parent, index: position.index + 1) }
    guard record.place.parent.map(tree.contains) ?? true else { return BlockPosition(index: tree.roots.count) }
    let siblings = tree.children(of: record.place.parent)
    let index = siblings.firstIndex { id in tree.placed[id].map { record.place.rank < $0.rank } ?? false } ?? siblings.count
    return BlockPosition(parent: record.place.parent, index: index)
  }
}

extension BlockRecord {
  /// Whether a type has a text at a place. One only a newer build knows may.
  static func holdsText(_ type: StoredChoice<BlockType>, at place: AttributePlace?) -> Bool {
    switch place {
    case nil: type.known?.hasText ?? true
    case .caption: type.known?.hasCaption ?? true
    case .cell: type.known.map { $0 == .tableRow } ?? true
    case .unknown: false
    }
  }
}
