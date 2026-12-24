import Foundation
import GRDB
import ShadowCore
import ShadowStore
import ShadowSync
import Synchronization

/// What a restore has put into the workspace and not brought to its end: the outermost pages of a copy, which are the new folder or the pages of a file of pages, with
/// the templates' own, and attachments whose files are in place while no record names them. Only this device knows them, since only it can go on or give up.
struct UnfinishedCopies: Sendable {
  static let name = "fo_local_copy"
  private static let running = Mutex<Set<String>>([])

  private let workspace: FolioWorkspace

  init(_ workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  /// Takes what a restore is about to write for itself, once nobody else has it: a backup's attachments keep their ids, so that a second restore of the same file, or the
  /// clean-up after one that was stopped, would remove what this one has put in place. Each `begin` needs its `end`.
  static func begin(_ items: [String]) async throws {
    while !claim(items) { try await Task.sleep(for: .milliseconds(20)) }
  }

  static func end(_ items: [String]) { running.withLock { $0.subtract(items) } }

  private static func claim(_ items: [String]) -> Bool {
    running.withLock { running in
      guard running.isDisjoint(with: items) else { return false }
      running.formUnion(items)
      return true
    }
  }

  static func note(_ items: [String], in database: Database) throws {
    guard !items.isEmpty else { return }
    try database.execute(sql: "CREATE TABLE IF NOT EXISTS \(name) (item TEXT PRIMARY KEY) STRICT, WITHOUT ROWID")
    try database.execute(sql: "INSERT OR IGNORE INTO \(name) (item) SELECT value FROM json_each(?)", arguments: [KeyList.text(items)])
  }

  static func forget(_ items: [String], in database: Database) throws {
    guard !items.isEmpty, try database.tableExists(name) else { return }
    try database.execute(sql: "DELETE FROM \(name) WHERE item IN (SELECT value FROM json_each(?))", arguments: [KeyList.text(items)])
  }

  /// Deletes what restores left that the end of the process stopped. One that is still running is left alone, as is a page the owner has taken out of the trash. Gives how
  /// many pages that was.
  func cleanUp() async throws(FolioError) -> Int {
    let noted = try await workspace.read { reads in try Self.items(in: reads) }
    let left = noted.filter { Self.claim([$0]) }
    defer { Self.end(left) }
    guard !left.isEmpty else { return 0 }
    try await removeFiles(left.compactMap { BlobID($0) })
    return try await deletePages(left.compactMap { PageID($0) })
  }

  /// Deletes the pages of a copy that failed, once its files are removed, and runs to its end even when it was cancelled. What cannot be deleted now is left to `cleanUp`.
  func takeBack(_ pages: [PageID], files: [String]) async {
    let work = Task {
      try await workspace.write { _, transaction in try Self.forget(files, in: transaction.database) }
      _ = try await deletePages(pages)
    }
    _ = await work.result
  }

  private func deletePages(_ pages: [PageID]) async throws(FolioError) -> Int {
    guard !pages.isEmpty else { return 0 }
    let hidden = try await workspace.write { moment, transaction in
      let reads = IndexReads(transaction)
      // A copy that has come to its end meanwhile is no longer noted.
      let noted = Set(try Self.items(in: reads))
      var hidden = [PageID]()
      for id in pages where noted.contains(id.text) {
        guard let page = try reads.page(id) else { continue }
        if case .template = page.place.container {
          // Only what is in the trash is deleted for good, and a template's page is not until now.
          try PageRecord.edit(id, in: &transaction) { $0.trashedAt = moment.millis }
        } else if page.trashedAt == nil {
          continue
        }
        hidden.append(id)
      }
      return hidden
    }
    let deleted = try await PageWrites(workspace).deleteForever(hidden)
    try await workspace.write { _, transaction in try Self.forget(pages.map(\.text), in: transaction.database) }
    return deleted.pages
  }

  /// A file no record was written for. Putting an empty one in its place gives the handle to remove it by, and is refused for one that the workspace holds.
  private func removeFiles(_ files: [BlobID]) async throws(FolioError) {
    guard !files.isEmpty, let blobs = workspace.blobs else { return }
    let work = ArchiveScratch.newDirectory(for: workspace)
    defer { try? FileManager.default.removeItem(at: work) }
    let empty = work.appending(path: "empty", directoryHint: .notDirectory)
    do {
      try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
      try Data().write(to: empty)
      for file in files {
        do throws(BlobError) {
          blobs.discard(try await blobs.stage(contentsOf: empty, as: file))
        } catch BlobError.alreadyHeld {}
      }
    } catch {
      throw .wrapping(error)
    }
    try await workspace.write { _, transaction in try Self.forget(files.map(\.description), in: transaction.database) }
  }

  private static func items(in reads: IndexReads) throws(FolioError) -> [String] {
    try reads.run { database in
      guard try database.tableExists(name) else { return [] }
      return try String.fetchAll(database, sql: "SELECT item FROM \(name) ORDER BY item")
    }
  }
}

extension UpkeepStep.Name {
  public static let copies: Self = "copies"
}

extension UpkeepStep {
  /// Deletes what a restore left behind that the end of the process stopped.
  public static let copies = UpkeepStep(.copies, .eachTime) { workspace in try await UnfinishedCopies(workspace).cleanUp() }
}
