import GRDB
import ShadowCore
import ShadowStore

/// Finds out, for one batch of what other devices deleted for good, which pages they deleted without having seen what was done to them: edited, taken out of the trash,
/// or moved out of what was in it. Those are lost, each with everything on it, and come back. One the owner had thrown away as well, after doing it, comes back in the
/// trash.
///
/// A page is deleted after what is on it, maybe batches later, so what goes from one that is still here waits for that.
struct LostPages {
  /// Where a page was here when its deletion arrived, which for the deleting device was in the trash.
  private struct Standing {
    var isInTrash = false
    /// When the page, or one it is inside of, was put in the trash.
    var trashings: [HLCTimestamp] = []
    var isThrownAwayHere = false

    var trashedAt: Int64? { trashings.map(\.wallMillis).max() }

    /// What becomes of the page for the sake of changes; nil without any.
    func fate(_ changes: [HLCTimestamp]) -> Fate? { changes.isEmpty ? nil : changes.allSatisfy(wasThrownAway) ? .trashed : .live }

    /// Whether the owner threw the page away after a change, on the device that made it. What was made anew has no device: it counts where that was done here.
    private func wasThrownAway(after change: HLCTimestamp) -> Bool {
      guard isInTrash else { return false }
      guard !change.isRecovered else { return isThrownAwayHere || trashings.contains(where: \.isRecovered) }
      return trashings.contains { $0.replica == change.replica && $0 >= change }
    }
  }

  /// Where a lost page comes back.
  private enum Fate: Int, Comparable {
    case trashed
    case live

    static func < (first: Fate, second: Fate) -> Bool { first.rawValue < second.rawValue }
  }

  private struct Piece {
    let record: any RecoverableRecord
    /// What the store says of one that was removed.
    let removed: JSONValue?
    /// When what the deleting device had not seen of it was written.
    let changes: [HLCTimestamp]
  }

  private let purges: [EntityRef: RemotePurge]
  private let transaction: ReadTransaction
  private let database: Database
  private var standings: [EntityRef: Standing] = [:]
  private var pieces: [PageID: [Piece]] = [:]
  private var lost: [EntityRef: Fate] = [:]

  /// Call it once the store and the index hold what a sync brought.
  static func note(_ purges: [EntityRef: RemotePurge], in transaction: ReadTransaction) throws {
    guard !purges.isEmpty else { return }
    var pages = try LostPages(purges, in: transaction)
    try pages.note()
  }

  private init(_ purges: [EntityRef: RemotePurge], in transaction: ReadTransaction) throws {
    self.purges = purges
    self.transaction = transaction
    database = transaction.database
    for ref in purges.keys.sorted() {
      guard let purge = purges[ref], let kind = FolioKind(ref.kind), kind != .page, kind != .template else { continue }
      guard let piece = piece(of: kind, ref, purge.before, unseen: purge.unseen), let page = try page(of: piece.record) else { continue }
      pieces[page, default: []].append(piece)
    }
  }

  private mutating func note() throws {
    let pages = try purges.keys.sorted().compactMap { ref in PageID(ref) }.map { page in
      (page: try record(PageRecord.self, page.ref) ?? unread(page), left: try piecesLeft(on: page))
    }
    let templates = try purges.keys.compactMap { ref in try TemplateID(ref).flatMap { _ in try record(TemplateRecord.self, ref) } }
    for (page, left) in pages { for piece in left.pieces { pieces[try self.page(of: piece.record) ?? page.id, default: []].append(piece) } }
    for (page, _) in pages { if let fate = try fate(of: page) { try lose(page, fate) } }
    for template in templates { if let fate = try fate(of: template) { try lose(template, fate) } }

    let going = lost.keys.filter { purges[$0] == nil }.sorted()
    for page in try going.compactMap({ ref in try PageID(ref).flatMap { _ in try record(PageRecord.self, ref) } }) {
      pieces[page.id, default: []] += try piecesLeft(on: page.id).pieces
      try putLost(page)
    }
    for (page, left) in pages {
      if lost[page.ref] != nil { try putLost(page) } else { try LostRecordTable.settle(page.id, isLost: false, in: database) }
      let inside = try pagesInside(page)
      if left.isAny || !inside.isEmpty { try LostRecordTable.putGone(page.id, in: database) }
      let standing = try standing(of: page.id)
      for var inner in inside where try inner.trashedAt == nil && standing.fate(changesLeft(on: inner.ref)) != .live {
        inner.trashedAt = standing.trashedAt
        try LostRecordTable.put(inner, on: page.id, .thrownAway, in: database)
      }
    }
    for template in try templates + going.compactMap({ ref in try TemplateID(ref).flatMap { _ in try record(TemplateRecord.self, ref) } }) {
      guard let fate = lost[template.ref] else { continue }
      try LostRecordTable.put(template, removed: fate == .trashed ? removal(of: template) : nil, on: template.root, .lost, in: database)
    }
    try noteWaiting()
  }

  private mutating func putLost(_ page: PageRecord) throws {
    try LostRecordTable.settle(page.id, isLost: true, in: database)
    try LostRecordTable.put(try returning(page), on: page.id, .lost, in: database)
    for piece in pieces[page.id] ?? [] { try LostRecordTable.put(piece.record, removed: piece.removed, on: page.id, .lost, in: database) }
  }

  private mutating func noteWaiting() throws {
    for (page, pieces) in pieces where purges[page.ref] == nil && lost[page.ref] == nil {
      guard try isHere(page.ref) else { continue }
      let standing = try standing(of: page)
      for piece in pieces {
        // Versions are deleted without their page too.
        if piece.record is VersionRecord { continue }
        // Neither is a value that another device gave to the new column of a database that came back.
        let hasMoved = try (piece.record as? CellRecord).map { try transaction.state(of: FolioKey.cell(row: $0.row, PageRecovery.recovered($0.property)).ref) != nil } ?? false
        if hasMoved, piece.changes.isEmpty { continue }
        // On a page that is not in the trash nothing waits: it stays, or its deletion had not seen it leave.
        if !standing.isInTrash, piece.removed != nil { continue }
        let state: LostRecordTable.State =
          switch standing.fate(piece.changes) {
          case _ where hasMoved || !standing.isInTrash: .lost
          case nil: .waiting
          case .trashed: .discarded
          case .live: .edited
          }
        try LostRecordTable.put(piece.record, removed: piece.removed, on: page, state, in: database)
      }
    }
  }

  // Whether a page is lost

  /// Nil for one that goes.
  private mutating func fate(of page: PageRecord) throws -> Fate? {
    let standing = try standing(of: page.id)
    guard standing.isInTrash else { return .live }
    let trashed = purges[page.ref].flatMap { clock(of: PageField.trashed.rawValue, in: $0.before) }
    var changes = changes(purges[page.ref]?.unseen ?? [], to: .page).filter { $0 != trashed } + (pieces[page.id] ?? []).flatMap(\.changes)
    if page.variant == .database {
      // Without their database rows lose their columns, and templates have no place at all.
      for row in try pagesInside(page) where row.trashedAt == nil { changes += try changesLeft(on: row.ref) }
      for template in try IndexReads(transaction).records(TemplateRecord.self, owner: page.id.text) { changes += try changesLeft(on: template.ref) }
    }
    let waited: Fate? = try LostRecordTable.has(.edited, on: page.id, in: database) ? .live : LostRecordTable.has(.discarded, on: page.id, in: database) ? .trashed : nil
    // Lines can be about to come back on the page, which was not in the trash when they went.
    let isLosing = try LostTextTable.holdsAny(of: page.id, in: database) || LostRecordTable.has(.lost, on: page.id, in: database)
    let losing: Fate? = isLosing ? (standing.isThrownAwayHere ? .trashed : .live) : nil
    return [standing.fate(changes), waited, losing].compactMap(\.self).max()
  }

  private mutating func fate(of template: TemplateRecord) throws -> Fate? {
    // Without its page a template is nothing.
    guard try lost[template.root.ref] != nil || PageRecovery.reborn(template.root.ref, in: transaction) != nil else { return nil }
    return try standing(of: template.id).isInTrash ? lost[template.root.ref] : .live
  }

  /// With the database that a row or a template needs, and the template that a page is the content of. The deletion of a large one can arrive in parts, and what it is
  /// needed by first.
  private mutating func lose(_ page: PageRecord, _ fate: Fate) throws {
    guard lost[page.ref].map({ $0 < fate }) ?? true else { return }
    lost[page.ref] = fate
    switch page.place.container {
    case .database(let id): if try isGoing(id.ref, standing(of: id)), let database = try record(PageRecord.self, id.ref) { try lose(database, fate) }
    case .template(let id): if try isGoing(id.ref, standing(of: id)), let template = try record(TemplateRecord.self, id.ref) { try lose(template, fate) }
    case .workspace, .page: break
    }
  }

  private mutating func lose(_ template: TemplateRecord, _ fate: Fate) throws {
    guard lost[template.ref].map({ $0 < fate }) ?? true else { return }
    lost[template.ref] = fate
    if let id = template.database, try isGoing(id.ref, standing(of: id)), let database = try record(PageRecord.self, id.ref) { try lose(database, fate) }
  }

  private func isGoing(_ ref: EntityRef, _ standing: Standing) throws -> Bool { try purges[ref] != nil || standing.isInTrash && isHere(ref) }

  /// The page as it comes back: out of the trash, or in it since the owner put it there.
  private mutating func returning(_ page: PageRecord) throws -> PageRecord {
    var page = page
    let holder = page.place.container.holder.flatMap { lost[$0] }
    switch lost[page.ref] {
    case .trashed:
      if page.trashedAt == nil, holder != .trashed, !page.place.container.isTemplate { page.trashedAt = try standing(of: page.id).trashedAt }
    case .live, nil:
      page.trashedAt = nil
      if holder == .trashed { page.place.move(to: .workspace, rank: page.place.rank) }
    }
    return page
  }

  /// What the store is to say of a template that comes back deleted, which counts as deleted from when the owner did so.
  private mutating func removal(of template: TemplateRecord) throws -> JSONValue {
    CommonField.removed(.object([:]), restoredAt: try standing(of: template.id).trashedAt ?? 0)
  }

  // Where a page was

  private mutating func standing(of page: PageID) throws -> Standing { try standing(of: page.ref) }
  private mutating func standing(of template: TemplateID) throws -> Standing { try standing(of: template.ref) }

  /// Where a page or a template was: first up to what is known already, then down again, since pages can be in pages in any number.
  private mutating func standing(of ref: EntityRef) throws -> Standing {
    var path = [(ref: EntityRef, holder: EntityRef?)]()
    var next = Optional(ref)
    while let ref = next, standings[ref] == nil {
      // Pages that are inside one another count as being at the top.
      standings[ref] = Standing()
      next = try holder(of: ref)
      path.append((ref, next))
    }
    for (ref, holder) in path.reversed() { standings[ref] = try ref.kind == FolioKind.template.entityKind ? template(ref, in: holder) : page(ref, in: holder) }
    return standings[ref] ?? Standing()
  }

  /// The page, database or template that a page is right inside of, and the database of a template.
  private func holder(of ref: EntityRef) throws -> EntityRef? {
    if ref.kind == FolioKind.template.entityKind { return try record(TemplateRecord.self, ref)?.database?.ref }
    guard try purges[ref] != nil || isHere(ref) else { return nil }
    return try record(PageRecord.self, ref)?.place.container.holder
  }

  private func page(_ ref: EntityRef, in holder: EntityRef?) throws -> Standing {
    let purge = purges[ref]
    guard let state = try purge?.before ?? transaction.state(of: ref), try purge != nil || isHere(ref) else {
      // Gone before what is in it.
      return Standing(isInTrash: try !LostRecordTable.holds(ref, in: database))
    }
    var standing = holder.flatMap { standings[$0] } ?? Standing()
    if PageRecord.reading(state, of: ref).entry?.record.trashedAt != nil { standing.isInTrash = true }
    if let purge {
      let hasLeft = [PageField.trashed, .place].contains { field in clock(of: field.rawValue, in: state).map { purge.unseen.contains($0) && !$0.isStamped } ?? false }
      // The deleting device found the page in the trash, so without a sign of it having left since, it still is there.
      if !hasLeft, holder.map({ purges[$0] == nil && !purge.isWhole }) ?? true { standing.isInTrash = true }
    }
    // The page can have been thrown away here before another device did so too.
    for scope in StateScope.allCases {
      guard let state = scope == .vault ? state : try transaction.state(of: ref, scope: scope), case .record(let fields) = state else { continue }
      guard let trashed = fields[field: PageField.trashed.rawValue], !trashed.value.isNull else { continue }
      standing.trashings.append(trashed.clock)
      if scope == .own { standing.isThrownAwayHere = true }
    }
    return standing
  }

  private func template(_ ref: EntityRef, in holder: EntityRef?) throws -> Standing {
    let purge = purges[ref]
    var standing = holder.flatMap { standings[$0] } ?? Standing()
    if let state = try purge?.before ?? transaction.state(of: ref), let entry = TemplateRecord.reading(state, of: ref).entry {
      let removed = clock(of: CommonField.removed.rawValue, in: state)
      if entry.isRemoved {
        standing.isInTrash = true
        if let removed { standing.trashings.append(removed) }
      }
      if let purge {
        // Deleting a template for good does not take a trash.
        standing.isInTrash = true
        standing.isInTrash = standing.fate(changes(purge.unseen, to: .template).filter { $0 != removed || !entry.isRemoved }) != .live
      }
    } else {
      standing.isInTrash = try !LostRecordTable.holds(ref, in: database)
    }
    return standing
  }

  // Records

  /// What is on a page that its deletion left, which it takes once it knows of it; a new page has no use for all of it.
  private func piecesLeft(on page: PageID) throws -> (pieces: [Piece], isAny: Bool) {
    let refs = try IndexReads(transaction).recordsOwned(by: [page], PagePurge.ownedKinds, limit: .max)
    let pieces = try refs.compactMap { ref -> Piece? in
      guard let kind = FolioKind(ref.kind), kind != .template, let state = try transaction.state(of: ref) else { return nil }
      return piece(of: kind, ref, state, unseen: Set(clocks(of: state)))
    }
    return (pieces, !refs.isEmpty)
  }

  /// Pages in another that its deletion left where they were.
  private func pagesInside(_ page: PageRecord) throws -> [PageRecord] {
    let reads = IndexReads(transaction)
    return try reads.pages(in: .page(page.id)) + reads.pages(in: .database(page.id))
  }

  private func page(of record: any RecoverableRecord) throws -> PageID? {
    switch record {
    case let option as OptionRecord: try self.record(PropertyRecord.self, option.property.ref)?.database
    // Its block may have been moved to another page since.
    case let conflict as ConflictRecord: try self.record(BlockRecord.self, conflict.block.ref)?.place.page ?? conflict.page
    default: PageID(record.indexOwner)
    }
  }

  /// One this build could never read, on which there may be something it can.
  private func unread(_ page: PageID) -> PageRecord {
    PageRecord(id: page, createdAt: purges[page.ref].map { clocks(of: $0.before) }?.map(\.wallMillis).min() ?? 0, place: PagePlace(.workspace, rank: .first))
  }

  /// A record as it was before the batch deleted it, or as it is.
  private func record<Record: RecoverableRecord>(_: Record.Type, _ ref: EntityRef) throws -> Record? {
    Record.reading(try purges[ref]?.before ?? transaction.state(of: ref), of: ref).entry?.record
  }

  private func piece(of kind: FolioKind, _ ref: EntityRef, _ state: EntityState, unseen: Set<HLCTimestamp>) -> Piece? {
    func read<Record: RecoverableRecord>(_: Record.Type) -> (any RecoverableRecord, Bool)? { Record.reading(state, of: ref).entry.map { ($0.record, $0.isRemoved) } }
    guard let (record, isRemoved) = kind.recoverable.flatMap({ read($0) }), case .record(let fields) = state else { return nil }
    return Piece(record: record, removed: isRemoved ? fields[field: CommonField.removed.rawValue]?.value : nil, changes: isRemoved ? [] : changes(unseen, to: kind))
  }

  private func isHere(_ ref: EntityRef) throws -> Bool {
    switch try transaction.state(of: ref) {
    case nil, .purged: false
    default: true
    }
  }

  // Changes

  /// Those that say that somebody did something on the page, or had when it was made anew. Merging a tag changes the records of pages nobody looked at.
  private func changes(_ clocks: Set<HLCTimestamp>, to kind: FolioKind) -> [HLCTimestamp] {
    switch kind {
    case .page, .template, .block, .cell, .conflict, .property, .option: clocks.filter { !$0.isStamped || $0.isRecovered }.sorted()
    case .pageTag, .view, .version, .tag, .settings: []
    }
  }

  /// The same for a record that the deletion of its page left where it was. The deleting device had never heard of it.
  private func changesLeft(on ref: EntityRef) throws -> [HLCTimestamp] {
    guard let state = try transaction.state(of: ref), let kind = FolioKind(ref.kind) else { return [] }
    return changes(Set(clocks(of: state)), to: kind)
  }

  private func clocks(of state: EntityState) -> [HLCTimestamp] {
    guard case .record(let fields) = state else { return [] }
    return fields.fields.values.map(\.clock)
  }

  private func clock(of field: String, in state: EntityState) -> HLCTimestamp? {
    guard case .record(let fields) = state else { return nil }
    return fields[field: field]?.clock
  }
}
