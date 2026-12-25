import Foundation
import GRDB
import ShadowCore
import ShadowStore
import ShadowSyncRuntime
import Testing

@testable import FolioCore

/// The owner's words a device holds. A version never changes, so each is read once.
struct KeptText {
  /// One of a character's copies, which templates and duplicates make.
  struct Copy: Hashable, Sendable {
    let character: Character
    let page: PageID
  }

  struct Words: Sendable {
    var copies = Set<Copy>()
    /// On pages, those in the trash and in templates included, and in conflicts, with the texts that are about to become one.
    var shown = Set<Character>()
    /// In versions as well.
    var all = Set<Character>()
  }

  private var versions = [VersionID: Set<Character>]()

  mutating func load(from device: FolioDevice) async throws -> Words {
    let (trees, conflicts, saved) = try await device.workspace.read { reads in
      let noted = try reads.run { database in
        let ids = try LostTextTable.ids(in: database)
        return ids.isEmpty ? [] : try LostTextTable.notes(ids, in: database).map(\.lost.text.plain)
      }
      let conflicts = try reads.all(ConflictRecord.self).map(\.text.plain)
      return (try reads.all(PageRecord.self).map { try reads.blocks(of: $0.id) }, conflicts + noted, try reads.all(VersionRecord.self).map(\.id))
    }
    var kept = Words()
    for tree in trees {
      let words = RandomOwner.words(tree.ordered, in: tree)
      kept.shown.formUnion(words)
      kept.copies.formUnion(words.map { Copy(character: $0, page: tree.page) })
    }
    for text in conflicts { kept.shown.formUnion(RandomOwner.characters(text)) }
    kept.all = kept.shown
    for version in saved {
      if versions[version] == nil {
        let tree = try await device.versions.detail(version).snapshot.blocks
        versions[version] = RandomOwner.words(tree.ordered, in: tree)
      }
      kept.all.formUnion(versions[version] ?? [])
    }
    return kept
  }
}

/// What several devices have to have in common once each has taken in everything the others did, or a list of what is wrong.
enum DeviceAgreement {
  static func faults(among devices: [FolioDevice]) async throws -> [String] {
    guard let first = devices.first else { return [] }
    var faults = [String]()
    let expected = try await contents(of: first)
    for device in devices {
      let own = try await contents(of: device)
      for (table, rows) in own where rows != expected[table] {
        let (mine, theirs) = (Set(rows), Set(expected[table] ?? []))
        faults.append("\(table) differs:\n  \(device.name) \(sample(mine.subtracting(theirs)))\n  \(first.name) \(sample(theirs.subtracting(mine)))")
      }
      faults += try await rebuildFaults(of: device).map { "\(device.name): \($0)" }
      if try await device.keep() > 0 { faults.append("\(device.name) still finds something lost") }
      let unsettled = try await unsettled(in: device)
      if !unsettled.isEmpty { faults.append("\(device.name) has not settled \(unsettled)") }
    }
    faults += try await reachFaults(in: first)
    return faults
  }

  static func contents(of device: FolioDevice) async throws -> [String: [String]] {
    try await device.workspace.store.read { try FolioReconcilerTests.contents(in: $0.database) }
  }

  private static func sample(_ rows: Set<String>) -> String { "\(rows.count): \(rows.sorted().prefix(3).map { String($0.prefix(700)) }.joined(separator: "\n    "))" }

  /// What a rebuild would change, with nothing changed.
  private static func rebuildFaults(of device: FolioDevice) async throws -> [String] {
    try await device.workspace.store.write { transaction in
      let kept = try FolioReconcilerTests.contents(in: transaction.database)
      try transaction.database.execute(sql: "INSERT INTO \(TextTable.search)(\(TextTable.search), rank) VALUES ('integrity-check', 1)")
      try FolioReconciler().rebuild(in: transaction.database)
      let rebuilt = try FolioReconcilerTests.contents(in: transaction.database)
      return kept.compactMap { table, rows in
        guard rows != rebuilt[table] else { return nil }
        let (mine, theirs) = (Set(rows), Set(rebuilt[table] ?? []))
        return "\(table) is not what a rebuild gives:\n  kept \(sample(mine.subtracting(theirs)))\n  rebuilt \(sample(theirs.subtracting(mine)))"
      }
    }
  }

  /// What syncs noted and nothing has settled. Pieces of a page in the trash can wait for as long as it is there.
  private static func unsettled(in device: FolioDevice) async throws -> [String] {
    try await device.workspace.read { reads in
      let (noted, waiting) = try reads.run { database in
        (try LostTextTable.ids(in: database) + LostRecordTable.pending(in: database), try LostRecordTable.waitingPages(in: database))
      }
      let ancestry = try PageAncestry(of: waiting, in: reads)
      return noted + waiting.filter { !ancestry.standing(of: $0).isTrashed }.map { "waiting for \($0)" }
    }
  }

  /// Every page is somewhere the owner can get to: in the sidebar, among the rows of a database there, in the trash or in a template, one that can be put back
  /// included. A page that is none of these, or a block on a page that is gone, is out of reach. So is a file no device can show.
  private static func reachFaults(in device: FolioDevice) async throws -> [String] {
    var faults = try await device.workspace.read { reads -> [String] in
      let records = try reads.all(PageRecord.self)
      let ancestry = try PageAncestry(of: records.map(\.id), in: reads)
      let sidebar = try SidebarTree.load(in: reads)
      let trash = Set(try TrashList.load(in: reads).items.map(\.id))
      let templates = Set(try reads.templates().map(\.id)).union(try DeletedTemplates.load(in: reads).templates.map(\.id))
      func isReached(_ page: PageID) -> Bool {
        var next: PageID? = page
        var steps = 0
        while let current = next, steps <= records.count {
          steps += 1
          if sidebar[current] != nil { return true }
          if case .trashed(let root) = ancestry.standing(of: current) { return trash.contains(root) }
          if case .template(let template) = ancestry.standing(of: current) { return templates.contains(template) }
          next = ancestry.parent(of: current)
        }
        return false
      }
      return records.filter { !isReached($0.id) }.map { page -> String in "\(page.id) \(page.title) in \(page.place.container) is out of reach" }
    }
    let health = try await WorkspaceHealth(device.workspace).check()
    if !health.unreadable.isEmpty { faults.append("unreadable: \(health.unreadable)") }
    if health.orphanedBlocks > 0 { faults.append("\(health.orphanedBlocks) blocks are on no page") }
    for file in try await WorkspaceHealth(device.workspace).missingFiles() where (try? await device.runtime.fetchBlob(file.blob)) == nil {
      faults.append("\(file.name) is nowhere")
    }
    return faults
  }
}
