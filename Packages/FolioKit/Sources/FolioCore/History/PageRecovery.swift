import Foundation
import GRDB
import ShadowCore
import ShadowStore

/// Makes anew what another device deleted for good without having seen what was done to it here (`LostPages`), and clears up what that deletion left. Several devices
/// can come to make the same page, so its ids are derived from the deleted ones and it is stamped as older than any edit. Where the page made anew was deleted for
/// good as well before this device could add what it has, that goes on in one derived from that.
struct PageRecovery {
  private static let batch = 500
  /// What a record belongs to comes before it.
  private static let kinds: [FolioKind] = [.template, .page, .property, .option, .view, .block, .cell, .pageTag, .conflict, .version]

  let workspace: FolioWorkspace

  func run() async throws(FolioError) {
    try await takeUpWaiting()
    guard try await workspace.read({ reads in try reads.run { try !LostRecordTable.pending(in: $0).isEmpty } }) else { return }
    // What a run that was stopped had made is made up to what there is now: the page can have gone since.
    try await workspace.write { _, transaction in try IndexReads(transaction).run { database in try LostRecordTable.startOver(in: database) } }
    // A sync can come between any two of these writes, and what it lost or deleted is then taken in as well.
    repeat {
      for kind in Self.kinds {
        while try await workspace.write({ moment, transaction in try Self.recover(kind, at: moment, in: &transaction) }) {}
      }
      while try await workspace.write({ _, transaction in try Self.clearUp(in: &transaction) }) {}
    } while try await !workspace.write({ moment, transaction in try Self.finish(at: moment, in: &transaction) })
  }

  static func recovered<Scope>(_ id: FolioID<Scope>) -> FolioID<Scope> { FolioID(recovered(id.uuid)) }

  /// What a deleted record was made anew as, if that is here.
  static func reborn(_ ref: EntityRef, in transaction: ReadTransaction) throws -> UUID? {
    guard let id = UUID(uuidString: ref.key.rawValue) else { return nil }
    let new = EntityRef(kind: ref.kind, key: EntityKey(uuid: recovered(id)))
    switch try transaction.state(of: new) {
    case nil: return nil
    case .purged: return try reborn(new, in: transaction)
    default: return recovered(id)
    }
  }

  static func reborn(_ ref: EntityRef, in transaction: borrowing WriteTransaction) throws(FolioError) -> UUID? {
    try IndexReads(transaction).run { database in try reborn(ref, in: ReadTransaction(database: database, registry: FolioSchema.registry)) }
  }

  /// For what still names records by the ids they had, those of the ones that were made anew.
  static func ids(in snapshot: PageSnapshot, _ reads: IndexReads) throws(FolioError) -> BundleIDs {
    let cells = (snapshot.cells ?? [:])
    var refs = snapshot.blocks.placed.keys.map(\.ref) + cells.keys.map(\.ref) + cells.values.flatMap(\.choices)
    if let database = snapshot.database { refs += database.properties.map(\.ref) + database.options.map(\.ref) + database.views.map(\.ref) }
    return try reads.run { database in
      let transaction = ReadTransaction(database: database, registry: FolioSchema.registry)
      var ids = BundleIDs()
      for ref in refs {
        if case .purged = try transaction.state(of: ref), let id = UUID(uuidString: ref.key.rawValue) { ids[id] = try reborn(ref, in: transaction) }
      }
      return ids
    }
  }

  private static func recovered(_ id: UUID) -> UUID { derivedID("\(FolioCore.identifier).recovered", id.lowercasedString) }

  private static func recovered(_ id: UUID, times: Int) -> UUID { (0..<times).reduce(id) { id, _ in recovered(id) } }
  private static func recovered<Scope>(_ id: FolioID<Scope>, times: Int) -> FolioID<Scope> { FolioID(recovered(id.uuid, times: times)) }

  /// How often a page is made anew for what is still lost of it: once more for every time that was deleted for good by a device that did not know of this. One the owner
  /// deleted on this device stays deleted.
  private static func times(_ page: PageID, in transaction: borrowing WriteTransaction) throws(FolioError) -> Int {
    var (times, new) = (1, recovered(page))
    while try isPurged(new.ref, in: transaction), try !isPurged(new.ref, .own, in: transaction) { (times, new) = (times + 1, recovered(new)) }
    return times
  }

  /// A page can have been taken out of the trash while its deletion was under way, which then stopped where it was, or have been deleted for good on this device too.
  /// One inside of a page that is gone was not taken out: it goes with that.
  private func takeUpWaiting() async throws(FolioError) {
    let pages = try await workspace.read { reads in try reads.run { database in try LostRecordTable.waitingPages(in: database) } }
    guard !pages.isEmpty else { return }
    try await workspace.write { _, transaction in
      let reads = IndexReads(transaction)
      let ancestry = try PageAncestry(of: pages, in: reads)
      for page in pages {
        let isGone = try Self.isPurged(page.ref, in: transaction)
        guard isGone || ancestry.stubs[page] != nil && !ancestry.standing(of: page).isTrashed && !ancestry.hasLostParent(page) else { continue }
        try reads.run { database in try LostRecordTable.settle(page, isLost: !isGone, in: database) }
      }
    }
  }

  /// Returns whether there may be more.
  private static func recover(_ kind: FolioKind, at moment: EditMoment, in transaction: inout WriteTransaction) throws(FolioError) -> Bool {
    guard let type = kind.recoverable else { return false }
    let reads = IndexReads(transaction)
    let noted = try reads.run { database in try LostRecordTable.noted(.lost, of: kind.rawValue, limit: batch, in: database) }
    guard !noted.isEmpty else { return false }
    let ids = try lostIDs(in: transaction)
    try recover(type, noted, ids, at: moment, in: &transaction)
    try reads.run { database in try LostRecordTable.mark(kind.rawValue, noted.map(\.key), .recovered, in: database) }
    return noted.count == batch
  }

  private static func recover<Record: RecoverableRecord>(
    _: Record.Type, _ noted: [LostRecordTable.Noted], _ ids: BundleIDs, at moment: EditMoment, in transaction: inout WriteTransaction
  ) throws(FolioError) {
    for item in noted {
      guard let lost = item.record(Record.self) else { continue }
      if let block = lost as? BlockRecord, let latest = try latest(of: block.id, times: times(item.page, in: transaction), in: transaction) {
        for text in item.removed == nil ? block.versionedTexts : [] where latest.record.text(at: text.place) != text.text {
          try BlockWrites.keep(text, of: ids(block.id), unlessSeen: latest.record.versions, on: ids(block.place.page), at: moment, in: &transaction)
        }
        continue
      }
      var ids = ids
      // What it belongs to can have come back before.
      for holder in lost.holders where try isPurged(holder, in: transaction) {
        guard let old = UUID(uuidString: holder.key.rawValue), ids[old] == nil else { continue }
        ids[old] = try reborn(holder, in: transaction)
      }
      switch lost.renamed(ids) {
      case let page as PageRecord:
        try fill(placed(page, from: lost.holders.first, ids, in: transaction), removed: nil, in: &transaction)
        // Also when another device has made it already, since this one adds what it had.
        try IndexReads(transaction).run { database in try RecoveredTable.note(page.id, at: moment.millis, in: database) }
      case let conflict as ConflictRecord: try fill(followingItsBlock(conflict, in: transaction), removed: item.removed, in: &transaction)
      case let record: try fill(record, removed: item.removed, in: &transaction)
      }
    }
  }

  /// The new ids of everything that comes back.
  private static func lostIDs(in transaction: borrowing WriteTransaction) throws(FolioError) -> BundleIDs {
    var ids = BundleIDs()
    for (page, lost) in try IndexReads(transaction).run({ database in try LostRecordTable.ids(in: database) }) {
      let times = try times(page, in: transaction)
      for id in lost { ids[id] = recovered(try latest(of: BlockID(id), times: times, in: transaction)?.id.uuid ?? id, times: times) }
    }
    return ids
  }

  /// A line that was written on under another id, its own being spent, comes back as that one alone. Nil for one that was not.
  private static func latest(of block: BlockID, times: Int, in transaction: borrowing WriteTransaction) throws(FolioError) -> (id: BlockID, record: BlockRecord)? {
    var id = block
    var next = BlockWrites.renewed(id)
    while try state(of: next.ref, in: transaction) != nil { (id, next) = (next, BlockWrites.renewed(next)) }
    guard id != block else { return nil }
    let (latest, reads) = (id, IndexReads(transaction))
    if let noted = try reads.run({ database in try LostRecordTable.noted(latest.ref, in: database)?.record(BlockRecord.self) }) { return (latest, noted) }
    for place in [latest, recovered(latest, times: times)] { if let record = try BlockRecord.read(place, in: transaction).entry?.record { return (latest, record) } }
    return nil
  }

  /// Where it was while that is still there. Else at the top of the workspace, where a row keeps its values as `WorkspaceHealth.repair` says.
  private static func placed(_ page: PageRecord, from holder: EntityRef?, _ ids: BundleIDs, in transaction: borrowing WriteTransaction) throws(FolioError) -> PageRecord {
    var page = page
    let isThere: Bool
    if let holder, let old = UUID(uuidString: holder.key.rawValue), let new = ids[old] {
      // The owner can have deleted the new one for good already.
      isThere = try !isPurged(EntityRef(kind: holder.kind, key: EntityKey(uuid: new)), in: transaction)
    } else {
      switch page.place.container {
      case .workspace: isThere = true
      case .page(let id), .database(let id): isThere = try PageAncestry(of: [id], in: IndexReads(transaction)).isLive(id)
      case .template(let id): isThere = try TemplateRecord.read(id, in: transaction).live != nil
      }
    }
    if !isThere { page.place.move(to: .workspace, rank: page.place.rank) }
    return page
  }

  /// A block can have left the page the conflict was kept on.
  private static func followingItsBlock(_ conflict: ConflictRecord, in transaction: borrowing WriteTransaction) throws(FolioError) -> ConflictRecord {
    let page = try BlockRecord.read(conflict.block, in: transaction).entry?.record.place.page ?? conflict.page
    return ConflictRecord(id: conflict.id, page: page, block: conflict.block, place: conflict.place, text: conflict.text, keptAt: conflict.keptAt)
  }

  private static func fill(_ record: some RecoverableRecord, removed: JSONValue?, in transaction: inout WriteTransaction) throws(FolioError) {
    let ref = record.ref
    let held = record is BlockRecord ? try BlockRecord.read(ref, in: transaction).entry?.record : nil
    try record.fill(removed: removed, in: &transaction)
    guard let block = record as? BlockRecord else { return }
    // Another device can have made it with another text, and either can be the one that stays.
    let reads = IndexReads(transaction)
    try reads.run { database in
      let transaction = ReadTransaction(database: database, registry: FolioSchema.registry)
      let state = try transaction.state(of: ref)
      for text in [held, block] { try LostTextTable.note(text, replacedBy: state, of: ref, in: transaction) }
    }
  }

  // What was not stored yet

  static func rescue(
    _ edited: BlockTree, from base: BlockTree, of page: PageRecord?, at moment: EditMoment, in transaction: inout WriteTransaction
  ) throws(FolioError) -> PageID? {
    guard try isPurged(edited.page.ref, in: transaction) else { throw .absent(edited.page.ref) }
    let times = try times(edited.page, in: transaction)
    let copy = recovered(edited.page, times: times)
    for page in [edited.page, copy] where try isPurged(page.ref, .own, in: transaction) { return nil }
    var ids = BundleIDs()
    ids.assign(copy, to: edited.page)
    var edited = edited
    for id in Set(edited.placed.keys).union(base.placed.keys) where try isPurged(id.ref, in: transaction) {
      var latest = try latest(of: id, times: times, in: transaction)?.id
      // An editor can hold a line twice, as it was saved under the other id and with words typed since under its own.
      if let saved = latest, let block = edited[saved] {
        if block == base[saved] { edited.replace([saved: nil]) } else { latest = nil }
      }
      ids[id.uuid] = recovered(latest ?? id, times: times).uuid
    }
    let new = edited.renamedInPlace(ids)
    if try PageRecord.read(copy, in: transaction).entry != nil {
      try BlockWrites.commit(new, from: base.renamedInPlace(ids), at: moment, in: &transaction)
    } else {
      var page = page ?? PageRecord(id: edited.page, createdAt: moment.millis, place: PagePlace(.workspace, rank: .first))
      page.trashedAt = nil
      try placed(page.renamed(ids), from: nil, ids, in: transaction).create(in: &transaction)
      try BlockWrites.commit(new, from: BlockTree(copy), at: moment, in: &transaction)
    }
    return copy
  }

  // What the deletion left

  /// One page at a time. Returns whether there may be more.
  private static func clearUp(in transaction: inout WriteTransaction) throws(FolioError) -> Bool {
    let reads = IndexReads(transaction)
    guard let gone = try reads.run({ database in try LostRecordTable.goneSettled(in: database) }) else { return false }
    let page = gone.page
    if try isPurged(page.ref, in: transaction) {
      let times = try times(page, in: transaction)
      let copy = try PageRecord.read(recovered(page, times: times), in: transaction).entry?.record
      try movePages(from: page, to: copy, in: &transaction)
      if let copy {
        try moveRows(from: page, to: copy.id, times: times, in: &transaction)
      } else {
        for template in try reads.records(TemplateRecord.self, owner: page.text) {
          for ref in try TemplateRefs.all(of: template, reads) { try TemplateRecord.purge(ref, in: &transaction) }
        }
      }
      let left = try reads.recordsOwned(by: [page], PagePurge.ownedKinds.filter { $0 != .template }, limit: PagePurge.recordsPerWrite)
      for ref in left { try PageRecord.purge(ref, in: &transaction) }
      guard left.count < PagePurge.recordsPerWrite else { return true }
    }
    try reads.run { database in try LostRecordTable.forget(LostRecordTable.gone, page.text, in: database) }
    return true
  }

  /// A page that was still in one that is gone goes on in the new one, or at the top of the workspace when the new one is in the trash and it was not.
  private static func movePages(from page: PageID, to copy: PageRecord?, in transaction: inout WriteTransaction) throws(FolioError) {
    let reads = IndexReads(transaction)
    for inner in try reads.pages(in: .page(page)) {
      let isThrownAway = try reads.run { database in try LostRecordTable.has(.thrownAway, inner.ref, in: database) }
      let container: PageContainer
      if let copy, copy.trashedAt == nil || isThrownAway || inner.trashedAt != nil {
        container = .page(copy.id)
      } else if !isThrownAway, inner.trashedAt == nil {
        container = .workspace
      } else {
        continue
      }
      try PageRecord.edit(inner.id, in: &transaction) { $0.place.move(to: container, rank: $0.place.rank) }
    }
  }

  /// A row has its values under the new columns there.
  private static func moveRows(from page: PageID, to copy: PageID, times: Int, in transaction: inout WriteTransaction) throws(FolioError) {
    let reads = IndexReads(transaction)
    let ids = try lostIDs(in: transaction)
    for row in try reads.pages(in: .database(page)) {
      for cell in try reads.records(CellRecord.self, owner: row.id.text) {
        let property = recovered(cell.property, times: times)
        guard try PropertyRecord.read(property, in: transaction).entry != nil else { continue }
        try fill(CellRecord(row: row.id, property: property, value: cell.value?.renamed(ids)), removed: nil, in: &transaction)
        try CellRecord.purge(cell.ref, in: &transaction)
      }
      try PageRecord.edit(row.id, in: &transaction) { $0.place.move(to: .database(copy), rank: $0.place.rank) }
    }
    for template in try reads.records(TemplateRecord.self, owner: page.text) { try TemplateRecord.edit(template.id, in: &transaction) { $0.database = copy } }
  }

  /// Returns whether everything noted was made anew: a sync can have lost more meanwhile, or have deleted a page that was just made, with half of what was on it.
  private static func finish(at moment: EditMoment, in transaction: inout WriteTransaction) throws(FolioError) -> Bool {
    let reads = IndexReads(transaction)
    let (isAnyLost, pages) = try reads.run { database in
      (try LostRecordTable.hasLost(in: database), try LostRecordTable.noted(.recovered, of: FolioKind.page.rawValue, limit: .max, in: database))
    }
    guard !isAnyLost else { return false }
    for page in pages where page.record(PageRecord.self) != nil {
      guard try state(of: recovered(page.page, times: times(page.page, in: transaction)).ref, in: transaction) == nil else { continue }
      try reads.run { database in try LostRecordTable.startOver(in: database) }
      return false
    }
    try keepInTrash(at: moment, in: &transaction)
    try reads.run { database in try LostRecordTable.forgetRecovered(in: database) }
    return true
  }

  /// Pages that were in the trash with the one around them, and would be at the top of the workspace now that it is gone.
  private static func keepInTrash(at moment: EditMoment, in transaction: inout WriteTransaction) throws(FolioError) {
    let reads = IndexReads(transaction)
    let kind = FolioKind.page.rawValue
    for item in try reads.run({ database in try LostRecordTable.noted(.thrownAway, of: kind, limit: .max, in: database) }) {
      if let page = item.record(PageRecord.self), let now = try PageRecord.read(page.id, in: transaction).entry?.record, now.place.container == page.place.container {
        try PageRecord.edit(page.id, in: &transaction) { $0.trashedAt = $0.trashedAt ?? page.trashedAt ?? moment.millis }
      }
      try reads.run { database in try LostRecordTable.forget(kind, item.key, in: database) }
    }
  }

  private static func isPurged(_ ref: EntityRef, _ scope: StateScope = .vault, in transaction: borrowing WriteTransaction) throws(FolioError) -> Bool {
    if case .purged = try state(of: ref, scope, in: transaction) { true } else { false }
  }

  private static func state(of ref: EntityRef, _ scope: StateScope = .vault, in transaction: borrowing WriteTransaction) throws(FolioError) -> EntityState? {
    do throws(StoreError) {
      return try transaction.state(of: ref, scope: scope)
    } catch {
      throw .wrapping(error)
    }
  }
}
