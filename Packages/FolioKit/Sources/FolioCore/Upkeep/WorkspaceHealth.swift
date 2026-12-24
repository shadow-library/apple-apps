import Foundation
import GRDB
import ShadowCore
import ShadowStore
import ShadowSync

/// What of a workspace is damaged or out of sight, as counts.
public struct HealthReport: Equatable, Sendable {
  /// Records this build cannot read, by kind: written by a newer build, or only partly arrived. They are kept as they are.
  public let unreadable: [FolioKind: Int]
  /// Pages whose parent is not in the workspace any more.
  public let orphanedPages: Int
  /// Rows whose database is not in the workspace any more.
  public let orphanedRows: Int
  /// Rings of pages that are inside one another, which moves on two devices can make. No path from the top of the workspace leads into one.
  public let loops: Int
  /// Blocks whose page was deleted for good before they arrived from another device, or has not arrived itself. They are shown nowhere.
  public let orphanedBlocks: Int
  /// Blocks shown at the end of their page because the block they were in is gone.
  public let looseBlocks: Int
  /// Files that pages, blocks and rows show and this device does not hold.
  public let missingFiles: Int
  public let missingBytes: Int

  /// Whether `WorkspaceHealth.repair` has pages to bring back.
  public var needsRepair: Bool { orphanedPages + orphanedRows + loops > 0 }
}

public struct RepairReport: Equatable, Sendable {
  /// How many pages were brought back. What is inside them came with them.
  public let pages: Int
  /// The folder made for them, when one was asked for and needed.
  public let folder: PageID?
}

/// Looks a whole workspace through, for the settings screen's data recovery. It takes as long as the workspace is large, so it is never run by itself.
public struct WorkspaceHealth: Sendable {
  private static let batch = 200

  let workspace: FolioWorkspace

  public init(_ workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  public func check() async throws(FolioError) -> HealthReport {
    let (counts, files) = try await read { transaction in
      let reads = IndexReads(transaction)
      return (try Self.counts(in: reads, lost: try LostPage.all(in: transaction)), try Self.namedFiles(in: reads))
    }
    let missing = try await workspace.missing(files)
    return HealthReport(
      unreadable: counts.unreadable, orphanedPages: counts.orphanedPages, orphanedRows: counts.orphanedRows, loops: counts.loops, orphanedBlocks: counts.orphanedBlocks,
      looseBlocks: counts.looseBlocks, missingFiles: missing.count, missingBytes: missing.reduce(0) { $0 + $1.bytes })
  }

  /// The files that pages, blocks and rows show and this device does not hold, each once. The smallest come first, so that fetching them in this order soon has most of
  /// them here.
  public func missingFiles() async throws(FolioError) -> [FileReference] {
    let named = try await read { transaction in try Self.namedFiles(in: IndexReads(transaction)) }
    return try await workspace.missing(named).sorted { ($0.bytes, $0.blob.description) < ($1.bytes, $1.blob.description) }
  }

  /// Builds the index again from the records, then puts pages that have lost their place at the end of the workspace, or in a new folder there when a title for one
  /// is given. A page keeps everything in it; a row becomes a page and keeps its values, which show again if it is moved back into a database that has their
  /// columns. Pages in the trash stay there.
  public func repair(folderTitle: String? = nil) async throws(FolioError) -> RepairReport {
    do throws(StoreError) {
      try await workspace.store.write { transaction in try FolioReconciler().rebuild(in: transaction.database) }
    } catch {
      throw .wrapping(error)
    }
    let lost = try await read { transaction in try LostPage.all(in: transaction) }
    guard !lost.isEmpty else { return RepairReport(pages: 0, folder: nil) }
    var folder: PageID?
    if let folderTitle {
      folder = try await workspace.write { moment, transaction in
        let id: PageID = moment.newID()
        let place = PagePlace(.workspace, rank: try Self.ranks(1, in: .workspace, IndexReads(transaction))[0])
        try PageRecord(id: id, variant: .folder, createdAt: moment.millis, title: folderTitle, place: place).create(in: &transaction)
        return id
      }
    }
    let container = folder.map(PageContainer.page) ?? .workspace
    var moved = 0
    for start in stride(from: 0, to: lost.count, by: Self.batch) {
      let batch = Array(lost[start..<min(start + Self.batch, lost.count)])
      moved += try await workspace.write { _, transaction in
        let ranks = try Self.ranks(batch.count, in: container, IndexReads(transaction))
        var moved = 0
        for (page, rank) in zip(batch, ranks) {
          // Moved or deleted since, by the owner or by a sync, it is not lost any more.
          guard let record = try PageRecord.read(page.id, in: transaction).entry?.record, record.place.container == page.container else { continue }
          try PageRecord.edit(page.id, in: &transaction) { $0.place = PagePlace(container, rank: rank) }
          moved += 1
        }
        return moved
      }
    }
    return RepairReport(pages: moved, folder: folder)
  }

  private func read<Value: Sendable>(_ body: @Sendable (ReadTransaction) throws -> Value) async throws(FolioError) -> Value {
    do throws(StoreError) {
      return try await workspace.store.read(body)
    } catch {
      throw .wrapping(error)
    }
  }

  private static func ranks(_ count: Int, in container: PageContainer, _ reads: IndexReads) throws(FolioError) -> [Rank] {
    let last = try reads.run { database in
      try String.fetchOne(
        database, sql: "SELECT rank FROM \(IndexTable.name(of: .page)) WHERE owner = ? ORDER BY parent DESC, rank DESC LIMIT 1", arguments: [ContainerKey.text(container)])
    }
    guard let ranks = Rank.between(last.flatMap { Rank($0) }, nil, count: count) else { throw FolioError(.invalidRecord, "The container has no room for more pages.") }
    return ranks
  }

  /// A report without what only the files on disk can say.
  private static func counts(in reads: IndexReads, lost: [LostPage]) throws(FolioError) -> HealthReport {
    try reads.run { database in
      let (pages, blocks, faults) = (IndexTable.name(of: .page), IndexTable.name(of: .block), FaultTable.name)
      let unreadable = try Row.fetchAll(database, sql: "SELECT kind, COUNT(*) AS number FROM \(faults) GROUP BY kind").reduce(into: [FolioKind: Int]()) { counts, row in
        if let kind = FolioKind(rawValue: row["kind"]) { counts[kind] = row["number"] }
      }
      let orphaned = try Int.fetchOne(
        database,
        sql: "SELECT COUNT(*) FROM \(blocks) WHERE owner NOT IN (SELECT key FROM \(pages)) AND owner NOT IN (SELECT key FROM \(faults) WHERE kind = ?)",
        arguments: [FolioKind.page.rawValue])
      let loose = try Int.fetchOne(
        database,
        sql: """
          SELECT COUNT(*) FROM \(blocks) AS block WHERE parent <> '' AND owner IN (SELECT key FROM \(pages))
          AND NOT EXISTS (SELECT 1 FROM \(blocks) AS holder WHERE holder.key = block.parent AND holder.owner = block.owner)
          """)
      return HealthReport(
        unreadable: unreadable, orphanedPages: lost.count { $0.reason == .orphanedPage }, orphanedRows: lost.count { $0.reason == .orphanedRow },
        loops: lost.count { $0.reason == .loop }, orphanedBlocks: orphaned ?? 0, looseBlocks: loose ?? 0, missingFiles: 0, missingBytes: 0)
    }
  }

  /// Every file and picture that a page, a block or a row names, each once, found by its form so that one a newer build named elsewhere is counted too.
  private static func namedFiles(in reads: IndexReads) throws(FolioError) -> [FileReference] {
    try reads.run { database in
      var files = [BlobID: FileReference]()
      for kind in [FolioKind.page, .block, .cell] {
        let rows = try String.fetchCursor(database, sql: "SELECT members FROM \(IndexTable.name(of: kind)) WHERE instr(members, '\"blob\"') > 0")
        while let members = try rows.next() {
          guard let json = try? CanonicalJSON.decode(Data(members.utf8), mode: .lenient) else { continue }
          for file in FileReference.all(in: json) where files[file.blob]?.bytes ?? 0 <= file.bytes { files[file.blob] = file }
        }
      }
      return Array(files.values)
    }
  }
}

extension FileReference {
  fileprivate static func all(in json: JSONValue) -> [FileReference] {
    var files = [FileReference]()
    var rest = [json]
    while let value = rest.popLast() {
      if let file = FileReference(stored: value) { files.append(file) }
      switch value {
      case .array(let elements): rest += elements
      case .object(let members): rest += members.values
      case .null, .bool, .int, .string: continue
      }
    }
    return files
  }
}

/// A page the tree cannot reach, and where it says it is. One stands for each ring of pages: with it moved out, the others hang from it again.
struct LostPage: Sendable, Equatable {
  enum Reason: Sendable {
    case orphanedPage
    case orphanedRow
    case loop
  }

  let id: PageID
  let container: PageContainer
  let reason: Reason

  /// In the order they had where they were. A page in the trash is not lost, and neither is one whose parent is there but written in a way this build cannot read:
  /// a newer build shows it where it belongs.
  static func all(in transaction: ReadTransaction) throws(FolioError) -> [LostPage] {
    let reads = IndexReads(transaction)
    let containers = try containers(in: reads)
    let unreadable = try unreadablePages(in: reads)
    var templates = Set(try reads.templates().map(\.id))
    var lost = [PageID: Reason]()
    for (id, container) in containers {
      switch container {
      case .workspace: continue
      case .page(let parent): if containers[parent] == nil, !unreadable.contains(parent) { lost[id] = .orphanedPage }
      case .database(let parent): if containers[parent] == nil, !unreadable.contains(parent) { lost[id] = .orphanedRow }
      case .template(let template):
        guard !templates.contains(template) else { continue }
        // A template that was only removed can be put back, and has its page for as long as it can.
        switch try TemplateRecord.read(template, in: transaction) {
        case .absent, .purged: lost[id] = .orphanedPage
        case .readable, .unreadable: templates.insert(template)
        }
      }
    }
    for id in loops(in: containers) { lost[id] = .loop }
    return try reads.pages(lost.keys).values.filter { $0.trashedAt == nil }
      .sorted { (ContainerKey.text($0.place.container), $0.place.rank, $0.id) < (ContainerKey.text($1.place.container), $1.place.rank, $1.id) }
      .compactMap { page in lost[page.id].map { LostPage(id: page.id, container: page.place.container, reason: $0) } }
  }

  /// Read from the index's keys alone, since a workspace can hold very many pages.
  private static func containers(in reads: IndexReads) throws(FolioError) -> [PageID: PageContainer] {
    try reads.run { database in
      var containers = [PageID: PageContainer]()
      let rows = try Row.fetchCursor(database, sql: "SELECT key, owner FROM \(IndexTable.name(of: .page))")
      while let row = try rows.next() {
        guard let id = PageID(row["key"] as String) else { continue }
        let parts = (row["owner"] as String).split(separator: ":", maxSplits: 1).map(String.init)
        containers[id] = PageContainer(name: parts.first ?? "", owner: parts.count > 1 ? parts[1] : nil)
      }
      return containers
    }
  }

  private static func unreadablePages(in reads: IndexReads) throws(FolioError) -> Set<PageID> {
    try reads.run { database in
      Set(try String.fetchAll(database, sql: "SELECT key FROM \(FaultTable.name) WHERE kind = ?", arguments: [FolioKind.page.rawValue]).compactMap { PageID($0) })
    }
  }

  /// The lowest id of each ring, which every device picks alike.
  private static func loops(in containers: [PageID: PageContainer]) -> [PageID] {
    var walks = [PageID: Int]()
    var found = [PageID]()
    for (walk, start) in containers.keys.enumerated() where walks[start] == nil {
      var next: PageID? = start
      while let current = next, let container = containers[current], walks[current] == nil {
        walks[current] = walk
        next = container.parent
      }
      guard let entry = next, walks[entry] == walk else { continue }
      var ring = [entry]
      while let after = containers[ring[ring.count - 1]]?.parent, after != entry { ring.append(after) }
      if let lowest = ring.min() { found.append(lowest) }
    }
    return found
  }
}
