import Foundation
import GRDB
import ShadowCore
import ShadowStore

/// Deleting a template only marks it, so that it can be taken back whole. Its content goes for good after as many days as the trash keeps pages, and only then do the
/// places that show a deleted reusable block get copies of their own.
extension TemplateWrites {
  public func delete(_ template: TemplateID) async throws(FolioError) {
    try await workspace.write { _, transaction in try TemplateRecord.remove(template, in: &transaction) }
  }

  public func restore(_ template: TemplateID) async throws(FolioError) {
    try await workspace.write { _, transaction in try TemplateRecord.restore(template, in: &transaction) }
  }

  /// Deletes for good the templates that were deleted longer ago than the trash keeps pages, and returns how many. Run it when the trash is emptied with
  /// `PageWrites.expireTrash`.
  @discardableResult
  public func purgeExpired(by clock: ExpiryClock = .device) async throws(FolioError) -> Int {
    let moment = workspace.moment()
    let expired = try await workspace.read { reads -> [DeletedTemplates.Item] in
      guard let days = try reads.trashDays() else { return [] }
      return try DeletedTemplates.load(in: reads).expired(after: days, at: moment)
    }
    let ripe = try await TrashExpiry(kind: .template, clock: clock).ripe(expired.map(\.id.text), in: workspace)
    var count = 0
    for item in expired where ripe.contains(item.id.text) { if try await purge(item.id, deletedAt: item.deletedAt) { count += 1 } }
    return count
  }

  /// Deletes a template with its content for good, whether it was deleted before or not. Every synced block that shows it becomes a copy first.
  public func deleteForever(_ template: TemplateID) async throws(FolioError) {
    guard try await purge(template, deletedAt: nil) else { throw .absent(template.ref) }
  }

  /// With `deletedAt` it stops as soon as the template is not the one deleted then any more, since the owner can take it back meanwhile. False when nothing was deleted.
  func purge(_ template: TemplateID, deletedAt: Date?) async throws(FolioError) -> Bool {
    let pages = try await workspace.read { reads in try SyncedUses.pages(showing: template, reads) }
    for page in pages { try await unlinkAll(of: template, deletedAt: deletedAt, on: page) }
    return try await workspace.write { _, transaction in
      let reads = IndexReads(transaction)
      guard let record = try DeletedTemplates.record(template, deletedAt: deletedAt, reads) else { return false }
      // A large deletion reaches another device in parts, and the first of them has to say that the rest is coming.
      try TemplateRecord.remove(template, in: &transaction)
      for ref in try TemplateRefs.all(of: record, reads) { try TemplateRecord.purge(ref, in: &transaction) }
      return true
    }
  }

  /// One page at a time, so that no write grows with the number of places. A page that went to the trash gets its copy too, in case it comes back.
  private func unlinkAll(of template: TemplateID, deletedAt: Date?, on page: PageID) async throws(FolioError) {
    try await workspace.write { moment, transaction in
      let reads = IndexReads(transaction)
      guard let record = try DeletedTemplates.record(template, deletedAt: deletedAt, reads), try reads.page(record.root) != nil else { return }
      let content = try TemplateContent.load(record, in: reads)
      guard !content.bundle.pages.keys.contains(page) else { return }
      let tree = try reads.blocks(of: page)
      let blocks = tree.ordered.filter { tree[$0]?.syncedTemplate == template }
      _ = try SyncedBlocks.unlink(blocks, on: page, with: content, at: moment, in: &transaction)
    }
  }
}

extension CommonField {
  private static let restored = "restored_at"

  /// What `removed` says of a record that a backup brings back removed: it counts as removed from then, or its time would be over at once.
  static func removed(_ value: JSONValue, restoredAt millis: Int64) -> JSONValue { .object((value.objectValue ?? [:]).merging([restored: millis.stored]) { $1 }) }

  fileprivate static func restoredAt(_ value: JSONValue) -> Date? { value[restored]?.intValue.map { Date(timeIntervalSince1970: Double($0) / 1000) } }
}

/// Templates that can still be taken back. Observe `template`.
public struct DeletedTemplates: Sendable, Equatable {
  public struct Item: Sendable, Equatable, Identifiable {
    public let template: TemplateRecord
    public let deletedAt: Date

    public var id: TemplateID { template.id }
  }

  /// Last deleted first.
  public let templates: [Item]

  public static func load(in reads: IndexReads) throws(FolioError) -> DeletedTemplates {
    let states = try reads.run { database in try ReadTransaction(database: database, registry: FolioSchema.registry).states(ofKind: FolioKind.template.entityKind) }
    let items = states.compactMap { ref, state in item(state, ref) }
    return DeletedTemplates(templates: items.sorted { ($0.deletedAt, $0.id) > ($1.deletedAt, $1.id) })
  }

  func expired(after days: Int, at moment: EditMoment) -> [Item] { templates.filter { moment.now.timeIntervalSince($0.deletedAt) >= Double(days) * 86_400 } }

  /// A template, also one that was deleted, which the index no longer lists.
  static func recordOrLive(_ id: TemplateID, _ reads: IndexReads) throws(FolioError) -> TemplateRecord? {
    if let live = try reads.template(id) { return live }
    return try item(id, reads)?.template
  }

  /// With `deletedAt`, the template only while it is the one deleted then: not once the owner took it back.
  static func record(_ id: TemplateID, deletedAt: Date?, _ reads: IndexReads) throws(FolioError) -> TemplateRecord? {
    guard let deletedAt else { return try recordOrLive(id, reads) }
    guard let item = try item(id, reads), item.deletedAt == deletedAt else { return nil }
    return item.template
  }

  private static func item(_ id: TemplateID, _ reads: IndexReads) throws(FolioError) -> Item? {
    item(try reads.run { database in try ReadTransaction(database: database, registry: FolioSchema.registry).state(of: id.ref) }, id.ref)
  }

  private static func item(_ state: EntityState?, _ ref: EntityRef) -> Item? {
    guard case .record(let fields) = state, let entry = TemplateRecord.reading(state, of: ref).entry, entry.isRemoved else { return nil }
    let removed = fields[field: CommonField.removed.rawValue]
    return Item(template: entry.record, deletedAt: max(removed?.clock.date ?? .distantPast, removed.flatMap { CommonField.restoredAt($0.value) } ?? .distantPast))
  }
}

/// Where a reusable block is shown, for a note before it is deleted.
public struct SyncedUses: Sendable, Equatable {
  /// Pages with a synced block that shows it, the trash and other templates included.
  public let pages: [PageID]

  /// Reads every synced block of the workspace: load it when it is asked for rather than observe it.
  public static func load(of template: TemplateID, in reads: IndexReads) throws(FolioError) -> SyncedUses { SyncedUses(pages: try pages(showing: template, reads)) }

  static func pages(showing template: TemplateID, _ reads: IndexReads) throws(FolioError) -> [PageID] {
    try reads.run { database in
      try String.fetchAll(
        database,
        sql: """
          SELECT DISTINCT owner FROM \(IndexTable.name(of: .block))
          WHERE json_extract(members, '$.attributes.template') = ? AND json_extract(members, '$.type') = ? ORDER BY owner
          """, arguments: [template.text, BlockType.synced.rawValue]
      ).compactMap { PageID($0) }
    }
  }
}

/// Everything a template consists of, in the order to delete it in: a page after what is on it and in it, and the template last.
enum TemplateRefs {
  static func all(of template: TemplateRecord, _ reads: IndexReads) throws(FolioError) -> [EntityRef] {
    let deleted = try DeletedTemplates.load(in: reads).templates.map(\.template)
    var refs = [EntityRef]()
    var templates = [template]
    var pages = [PageID]()
    var seen = Set<PageID>()
    while true {
      if let next = templates.popLast() {
        refs.append(next.ref)
        pages.append(next.root)
      } else if let page = pages.popLast() {
        guard seen.insert(page).inserted else { continue }
        refs.append(page.ref)
        refs += try reads.recordsOwned(by: [page], PagePurge.ownedKinds.filter { $0 != .template }, limit: .max)
        pages += try (reads.pages(in: .page(page)) + reads.pages(in: .database(page))).map(\.id)
        templates += try reads.records(TemplateRecord.self, owner: page.text) + deleted.filter { $0.database == page }
      } else {
        return refs.reversed()
      }
    }
  }
}
