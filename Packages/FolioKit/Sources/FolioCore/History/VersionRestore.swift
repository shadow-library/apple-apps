import Foundation
import GRDB
import ShadowCore
import ShadowStore
import ShadowSync

public struct VersionRestoration: Equatable, Sendable {
  /// The version the page was kept as before anything changed; nil when the page already was as the version has it. Restoring it takes the restore back.
  public let saved: VersionID?
  /// Files the page names again whose bytes this device does not hold.
  public let missingFiles: [FileReference]
}

public struct VersionCopy: Equatable, Sendable {
  public let page: PageID
  public let missingFiles: [FileReference]
}

extension VersionWrites {
  private static let attempts = 5

  /// Makes the page what it was, after keeping what it is now as a version. Only what differs is written, so an edit another device makes meanwhile to something
  /// else stays. A block that is gone comes back under its own id, so links to it work again. What a page is not restored to: its place, its lock and the trash.
  public func restore(_ version: VersionID) async throws(FolioError) -> VersionRestoration {
    let record = try await record(version)
    let target = try await storage.snapshot(of: record)
    let missing = try await missingFiles(of: target)
    for _ in 0..<Self.attempts {
      guard let current = try await workspace.read({ reads in try PageSnapshot.load(record.page, in: reads) }) else { throw .absent(record.page.ref) }
      guard current.digest != target.digest else { return VersionRestoration(saved: nil, missingFiles: missing) }
      let packed = try await storage.pack(current)
      let saved = try await workspace.write { moment, transaction -> VersionID? in
        // An edit saved since the page was read is in no version yet; it is read again and kept first.
        guard let now = try PageSnapshot.load(record.page, in: IndexReads(transaction)) else { throw FolioError.absent(record.page.ref) }
        guard now == current else { return nil }
        let saved = try Self.keep(packed, reason: .beforeRestore, at: moment, in: &transaction)
        try SnapshotRestorer(page: record.page, moment: moment).write(target, over: now, in: &transaction)
        return saved
      }
      if let saved { return VersionRestoration(saved: saved, missingFiles: missing) }
    }
    throw .pageBusy(record.page)
  }

  /// Makes a new page of the version, right after the page it is of, or at the end of the workspace when that has no place the owner sees. Everything in the copy
  /// has its own id. A database's copy has no rows, since a version of a database holds none.
  public func restoreAsCopy(_ version: VersionID, title: String? = nil) async throws(FolioError) -> VersionCopy {
    let record = try await record(version)
    let target = try await storage.snapshot(of: record)
    let missing = try await missingFiles(of: target)
    let page = try await workspace.write { moment, transaction in
      let (place, shifted) = try Self.placeForCopy(of: record.page, in: IndexReads(transaction))
      for (id, rank) in shifted { try PageRecord.edit(id, in: &transaction) { $0.place.rank = rank } }
      var content = target.content(id: record.page, at: place, createdAt: moment.millis)
      if let title { content.page.title = title }
      content.tags = try content.tags.filter { try TagRecord.read($0, in: transaction).live != nil }
      let copy = ContentBundle(roots: [record.page], pages: [record.page: content]).renamed { (moment.newID() as PageID).uuid }
      try BundleWriter.write(copy, at: moment, in: &transaction)
      return copy.roots[0]
    }
    return VersionCopy(page: page, missingFiles: missing)
  }

  private func record(_ version: VersionID) async throws(FolioError) -> VersionRecord {
    guard let record = try await workspace.read({ reads in try reads.record(VersionRecord.self, version.ref) }) else { throw .absent(version.ref) }
    return record
  }

  private func missingFiles(of snapshot: PageSnapshot) async throws(FolioError) -> [FileReference] { try await workspace.missing(snapshot.files) }

  /// The page's own container while the owner can get to it. A template's page has no neighbours, and one whose parents are gone or go round in a loop is not found.
  private static func containerForCopy(of page: PageID, in reads: IndexReads) throws(FolioError) -> PageContainer {
    guard let place = try reads.page(page)?.place, place.container.parent != nil else { return .workspace }
    let path = try reads.ancestors(of: page)
    guard let outermost = path.first, outermost.place.container.parent == nil, path.allSatisfy({ $0.trashedAt == nil }) else { return .workspace }
    return place.container
  }

  private static func placeForCopy(of page: PageID, in reads: IndexReads) throws(FolioError) -> (place: PagePlace, shifted: [(id: PageID, rank: Rank)]) {
    let container = try containerForCopy(of: page, in: reads)
    let siblings = try reads.run { database in
      try Row.fetchAll(database, sql: "SELECT key, rank FROM \(IndexTable.name(of: .page)) WHERE owner = ? ORDER BY parent, rank, key", arguments: [ContainerKey.text(container)])
        .compactMap { row -> (id: PageID, rank: Rank)? in
          guard let id = PageID(row["key"] as String), let rank = Rank(row["rank"] as String) else { return nil }
          return (id, rank)
        }
    }
    let index = siblings.firstIndex { $0.id == page }.map { $0 + 1 } ?? siblings.count
    let plan = RankPlan(inserting: 1, at: index, in: siblings)
    return (PagePlace(container, rank: plan.inserted.first ?? .first), plan.shifted)
  }
}

extension FolioWorkspace {
  /// Those of the files whose bytes this device does not hold.
  func missing(_ files: [FileReference]) async throws(FolioError) -> [FileReference] {
    guard !files.isEmpty, let blobs else { return files }
    do throws(BlobError) {
      let held = try await blobs.held(among: files.map(\.blob))
      return files.filter { !held.contains($0.blob) }
    } catch {
      throw .wrapping(error)
    }
  }
}

/// Writes what differs between a page and one of its versions.
struct SnapshotRestorer {
  let page: PageID
  let moment: EditMoment

  func write(_ target: PageSnapshot, over current: PageSnapshot, in transaction: inout WriteTransaction) throws(FolioError) {
    try PageRecord.edit(page, in: &transaction) { page in
      page.title = target.title
      page.keptIcon = target.keptIcon
      page.keptCover = target.keptCover
      page.summary = target.summary
      page.layout = target.layout
      page.touch(at: moment.millis)
    }
    try BlockWrites.commit(try blocks(of: target, over: current.blocks, in: transaction), from: current.blocks, at: moment, in: &transaction)
    try writeTags(target.tags, over: current.tags, in: &transaction)
    if let cells = target.cells { try write(cells, over: current.cells ?? [:], in: &transaction) }
    if let database = target.database { try write(database, over: current.database ?? DatabaseContent(), in: &transaction) }
  }

  /// The version's blocks, under new ids where the page cannot have the old one back: a block that lives on another page now stays there, and an id purged with
  /// its record is spent.
  private func blocks(of target: PageSnapshot, over current: BlockTree, in transaction: borrowing WriteTransaction) throws(FolioError) -> BlockTree {
    var ids = BundleIDs(of: ContentBundle()) { (moment.newID() as PageID).uuid }
    var isRenewed = false
    for id in target.blocks.ordered where !current.contains(id) {
      switch try BlockRecord.read(id, in: transaction) {
      case .absent: continue
      case .readable(let entry) where entry.isRemoved || entry.record.place.page == page: continue
      case .readable, .purged, .unreadable:
        ids.assign(moment.newID(), to: PageID(id.uuid))
        isRenewed = true
      }
    }
    guard isRenewed else { return target.blocks }
    var entries = [BlockID: PlacedBlock?]()
    for (id, entry) in target.blocks.placed { entries[ids(id)] = .some(PlacedBlock(entry.block.renamed(ids), parent: entry.parent.map { ids($0) }, rank: entry.rank)) }
    var tree = BlockTree(page)
    tree.replace(entries)
    return tree
  }

  private func writeTags(_ target: [TagID], over current: [TagID], in transaction: inout WriteTransaction) throws(FolioError) {
    for tag in current where !target.contains(tag) { try PageTagRecord.remove(FolioKey.pageTag(page, tag).ref, in: &transaction) }
    // A tag the owner deleted since stays deleted.
    for (step, tag) in target.enumerated() where !current.contains(tag) {
      guard try TagRecord.read(tag, in: transaction).live != nil else { continue }
      try PageTagRecord(page: page, tag: tag, addedAt: moment.millis + Int64(step)).put(in: &transaction)
    }
  }

  private func write(_ target: [PropertyID: CellValue], over current: [PropertyID: CellValue], in transaction: inout WriteTransaction) throws(FolioError) {
    for property in Set(target.keys).union(current.keys).sorted() where target[property] != current[property] {
      try CellRecord(row: page, property: property, value: target[property]).save(in: &transaction)
    }
  }

  /// Columns and views added since go, and come back with the version kept before the restore. Choices added since stay: rows hold them, and a database's version
  /// says nothing about its rows.
  private func write(_ target: DatabaseContent, over current: DatabaseContent, in transaction: inout WriteTransaction) throws(FolioError) {
    for property in target.properties { try put(property, in: &transaction) }
    for option in target.options { try put(option, in: &transaction) }
    for view in target.views { try put(view, in: &transaction) }
    let properties = Set(target.properties.map(\.id))
    for property in current.properties where !properties.contains(property.id) { try PropertyRecord.remove(property.id, in: &transaction) }
    let views = Set(target.views.map(\.id))
    guard !views.isEmpty else { return }
    for view in current.views where !views.contains(view.id) { try ViewRecord.remove(view.id, in: &transaction) }
  }

  private func put<Record: IdentifiedFolioRecord & RemovableFolioRecord>(_ record: Record, in transaction: inout WriteTransaction) throws(FolioError) {
    switch try Record.read(record.id, in: transaction) {
    case .absent, .readable: try record.put(in: &transaction)
    case .purged, .unreadable: return
    }
  }
}
