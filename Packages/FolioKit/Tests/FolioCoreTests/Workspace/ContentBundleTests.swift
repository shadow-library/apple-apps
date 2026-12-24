import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import FolioCore

@Suite("ContentBundle", TestTimeLimit.standard)
struct ContentBundleTests {
  /// A page that holds a database with one of each reference, and a subpage.
  static func sample(_ moment: EditMoment) -> ContentBundle {
    let (root, database, row, subpage): (PageID, PageID, PageID, PageID) = (moment.newID(), moment.newID(), moment.newID(), moment.newID())
    let (status, relation, formula): (PropertyID, PropertyID, PropertyID) = (moment.newID(), moment.newID(), moment.newID())
    let (option, view, tag): (OptionID, ViewID, TagID) = (moment.newID(), moment.newID(), moment.newID())
    let ranks = Rank.between(nil, nil, count: 3) ?? []
    var link = BlockAttributes()
    link.page = database
    link.view = view
    var target = PropertyConfig()
    target.relatedDatabase = database
    var formulaConfig = PropertyConfig()
    formulaConfig.formula = "prop(\"\(status.text)\")"
    var options = ViewOptions()
    options.calculations = [.property(status): .countAll]
    let content = DatabaseContent(
      properties: [
        PropertyRecord(id: status, database: database, name: "Status", type: .status, rank: ranks[0]),
        PropertyRecord(id: relation, database: database, name: "Blocks", type: .relation, config: target, rank: ranks[1]),
        PropertyRecord(id: formula, database: database, name: "Copy", type: .formula, config: formulaConfig, rank: ranks[2]),
      ], options: [OptionRecord(id: option, property: status, name: "Done", color: .green, group: .done, rank: ranks[0])],
      views: [
        ViewRecord(
          id: view, database: database, name: "Board", layout: .board, filter: .condition(FilterCondition(.property(status), .equals, .options([option]))),
          sorts: [SortRule(.property(status))], grouping: GroupingRule(.property(status), hidden: [option.text]), columns: [ViewColumn(.property(status))], options: options,
          rank: ranks[0])
      ])
    let pages = [
      PageContent(
        PageRecord(id: root, createdAt: moment.millis, title: "Project", place: PagePlace(.workspace, rank: .first)),
        blocks: BlockTree(
          root,
          [
            BlockBranch(
              Block(.toggle, RichText([InlineSpan("Row", InlineStyle(target: .page(row))), InlineSpan(" and more")])), [BlockBranch(Block(.databaseView, attributes: link))])
          ]), tags: [tag]),
      PageContent(
        PageRecord(id: database, variant: .database, createdAt: moment.millis, title: "Tasks", place: PagePlace(.page(root), rank: .first)), database: content),
      PageContent(
        PageRecord(id: row, createdAt: moment.millis, title: "Row", place: PagePlace(.database(database), rank: .first)),
        cells: [status: .option(option), relation: .relation([row])]),
      PageContent(PageRecord(id: subpage, createdAt: moment.millis, title: "Subpage", place: PagePlace(.page(root), rank: .first))),
    ]
    return ContentBundle(roots: [root], pages: Dictionary(uniqueKeysWithValues: pages.map { ($0.page.id, $0) }), tags: [tag: TagRecord(id: tag, name: "work", color: .blue)])
  }

  @Test func shouldReadBackWhatItWrote() async throws {
    let desk = try TestDesk()
    let written = try await desk.workspace.write { moment, transaction in
      let bundle = Self.sample(moment)
      try BundleWriter.write(bundle, at: moment, in: &transaction)
      return bundle
    }
    let read = try await desk.workspace.read { try $0.bundle(of: written.roots) }
    #expect(read == written)
  }

  @Test func shouldNameNoOldIDAfterACopy() async throws {
    let desk = try TestDesk()
    let moment = desk.workspace.moment()
    let bundle = Self.sample(moment)
    let copy = bundle.renamed { UUID.v7() }
    var old = Set<String>()
    for content in bundle.pages.values {
      old.insert(content.page.id.text)
      old.formUnion(content.blocks.ordered.map(\.text))
      guard let database = content.database else { continue }
      old.formUnion(database.properties.map(\.id.text))
      old.formUnion(database.options.map(\.id.text) + database.views.map(\.id.text))
    }
    try await desk.workspace.write { moment, transaction in try BundleWriter.write(copy, into: .workspace, at: moment, in: &transaction) }
    let lines = try await desk.workspace.store.pendingChanges(limit: .max).map { String(decoding: $0.line, as: UTF8.self) }.joined()
    #expect(old.filter(lines.contains).isEmpty)
    #expect(old.count == 11)
    #expect(try await desk.workspace.read { try $0.bundle(of: copy.roots) }.pages.count == bundle.pages.count)
  }

  @Test func shouldFindWhatIsInTheTrashThroughAnyAncestor() async throws {
    let desk = try TestDesk()
    let bundle = try await desk.workspace.write { moment, transaction in
      let bundle = Self.sample(moment)
      try BundleWriter.write(bundle, at: moment, in: &transaction)
      return bundle
    }
    let root = try #require(bundle.roots.first)
    let row = try #require(bundle.pages.values.first { $0.page.title == "Row" }).page.id
    #expect(try await desk.workspace.read { try $0.isLive(row) })
    #expect(try await desk.workspace.read { try $0.ancestors(of: row) }.map(\.title) == ["Project", "Tasks"])
    try await desk.workspace.write { moment, transaction in try PageRecord.edit(root, in: &transaction) { $0.trashedAt = moment.millis } }
    #expect(try await !desk.workspace.read { try $0.isLive(row) })
  }
}
