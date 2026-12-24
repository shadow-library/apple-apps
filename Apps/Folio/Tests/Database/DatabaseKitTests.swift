import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Starting a database", TestTimeLimit.standard)
struct DatabaseKitTests {
  @Test("should give an empty database the properties and views of a kit, once", arguments: DatabaseKit.allCases)
  func shouldApplyKits(kit: DatabaseKit) async throws {
    let workspace = FolioWorkspace(try FolioStore.openInMemory())
    let database = try await PageWrites(workspace).createDatabase(DatabaseDraft(title: "Work", viewName: "Table")).page
    let empty = try #require(try await snapshot(of: database, in: workspace))
    #expect(DatabaseKit.suits(empty))

    try await kit.apply(to: database, in: workspace)
    let filled = try #require(try await snapshot(of: database, in: workspace))
    #expect(Set(kit.properties.map(\.name)).isSubset(of: filled.fields.map(\.name)))
    #expect(Set(kit.views).isSubset(of: filled.views.compactMap(\.layout.known)))
    #expect(!DatabaseKit.suits(filled))

    try await kit.apply(to: database, in: workspace)
    let again = try #require(try await snapshot(of: database, in: workspace))
    #expect(again.fields.map(\.key) == filled.fields.map(\.key))
    #expect(again.views.map(\.id) == filled.views.map(\.id))
  }

  @Test("should list the owner's own currency first and once")
  func shouldListCurrencies() {
    let all = Currencies.matching("")
    #expect(all.first == Currencies.own)
    #expect(Set(all).count == all.count)
    #expect(Currencies.matching("zzzzzz").isEmpty)
  }

  private func snapshot(of database: PageID, in workspace: FolioWorkspace) async throws -> DatabaseSnapshot? {
    let context = DatabaseContext(workspace.moment())
    return try await workspace.read { try DatabaseSnapshot.load(database, context: context, in: $0) }
  }
}
