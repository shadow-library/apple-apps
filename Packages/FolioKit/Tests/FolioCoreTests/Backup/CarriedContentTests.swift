import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import ShadowTestSupport
import Testing

@testable import FolioCore

/// What belongs to pages without standing in them, on its way into another workspace and into a copy beside them.
@Suite("What copies bring along", TestTimeLimit.property)
struct CarriedContentTests {
  /// The ways out of a workspace and into another one.
  enum Way: CaseIterable {
    case backup
    case pages
    case markdown
  }

  private func bring(_ pages: [PageID], from desk: TestDesk, by way: Way) async throws -> TestDesk {
    let folder = try ArchiveFolder()
    let other = try TestDesk(seed: 2)
    switch way {
    case .backup:
      let url = try await BackupExporter(desk.workspace, appVersion: "1").export(to: folder.file("a.foliobackup")).url
      _ = try await BackupRestorer(other.workspace).restoreAsCopy(from: url, folder: "Copy")
    case .pages:
      let url = try await BundleArchive(desk.workspace, appVersion: "1").save(pages, to: folder.file("a.foliopages")).url
      _ = try await BundleArchive(other.workspace, appVersion: "1").bringIn(from: url)
    case .markdown:
      let target = try ImportDesk(seed: 9)
      _ = try await target.bring(target.zip(try await Trip(desk).files, as: "Workspace.zip"))
      return target.desk
    }
    return other
  }

  private func only<Record: IndexedRecord>(_: Record.Type, in desk: TestDesk) async throws -> Record {
    let records = try await desk.workspace.read { try $0.all(Record.self) }
    return try #require(records.count == 1 ? records.first : nil, "\(records)")
  }

  @Test(arguments: Way.allCases) func shouldKeepATagOnlyAViewNames(way: Way) async throws {
    let desk = try TestDesk()
    let database = try await desk.addPage("Tasks", variant: .database)
    let tag = try await desk.workspace.write { moment, transaction in
      let tag = TagRecord(id: moment.newID(), name: "home")
      try tag.create(in: &transaction)
      return tag.id
    }
    let newer: JSONValue = ["nearby": ["tag": .string(tag.text)]]
    _ = try await desk.addView("Table", of: database, .table) { view in
      var condition = FilterCondition(.tags, .contains, .tags([tag]))
      condition.rest = StoredRest(of: ["later": .string(tag.text)], readAs: [:])
      view.filter = .all([.condition(condition), .unknown(newer)])
      view.grouping = GroupingRule(.tags, hidden: ["none", tag.text])
    }
    let other = try await bring([database], from: desk, by: way)
    let (made, view) = (try await only(TagRecord.self, in: other), try await only(ViewRecord.self, in: other))
    #expect(made.name == "home" && made.id != tag)
    #expect(
      view.filter?.stored == ["all": [["field": "tags", "is": "contains", "value": ["tags": [made.id.stored]], "later": made.id.stored], ["nearby": ["tag": made.id.stored]]]])
    #expect(view.grouping?.hidden == ["none", made.id.text])
  }

  @Test(arguments: [Way.backup, .pages]) func shouldKeepTheTemplatesOfADatabasesRows(way: Way) async throws {
    let desk = try TestDesk()
    let database = try await PageWrites(desk.workspace).createDatabase(DatabaseDraft(title: "Tasks", viewName: "Table"), in: .workspace).page
    let points = try await desk.databases.addProperty(PropertyDraft("Points", .number), to: database)
    let template = try await desk.addTemplate("Bug", title: "New bug", [BlockBranch(Block(.paragraph, "Steps"))], for: database)
    try await desk.workspace.write { _, transaction in try CellRecord(row: template.root, property: points, value: .number(3)).save(in: &transaction) }
    try await desk.templates.setDefault(template.id, forRowsOf: database)

    let other = try await bring([database], from: desk, by: way)
    let copy = try #require(try await other.workspace.pages(titled: "Tasks").first).id
    let rows = try await other.workspace.read { try RowTemplates.load(for: copy, in: $0) }
    let made = try #require(rows.templates.first)
    #expect(rows.templates.count == 1 && made.name == "Bug" && rows.defaultTemplate == made.id)
    #expect(try await other.texts(of: made.root) == ["Steps"])
    #expect(try await other.workspace.read { try $0.cells(of: made.root) }.map(\.value) == [.number(3)])
  }

  @Test(arguments: Way.allCases, [false, true]) func shouldKeepWhatSyncedBlocksShow(way: Way, isDeleted: Bool) async throws {
    let desk = try TestDesk()
    let inner = try await desk.addReusable("Inner", ["Deep"])
    let outer = try await desk.addReusable("Outer", ["Shown"])
    _ = try await desk.synced.insert(inner.id, into: outer.root)
    let page = try await desk.addPage("Page")
    _ = try await desk.synced.insert(outer.id, into: page)
    if isDeleted { for template in [inner, outer] { try await desk.templates.delete(template.id) } }

    let other = try await bring([page], from: desk, by: way)
    let copy = try #require(try await other.workspace.pages(titled: "Page").first).id
    #expect(try await shown(on: copy, in: other) == ["Shown", "Deep"])
  }

  /// The words a reader sees, those of synced blocks among them.
  private func shown(on page: PageID, in desk: TestDesk) async throws -> [String] {
    let (tree, synced) = try await desk.workspace.read { reads in (try reads.blocks(of: page), try SyncedContent.load(on: page, in: reads)) }
    func words(_ tree: BlockTree, _ path: [TemplateID]) -> [String] {
      tree.ordered.flatMap { id -> [String] in
        guard let block = tree[id] else { return [] }
        guard block.type == .synced else { return [block.text.plain] }
        guard let template = block.attributes.template, case .shown(let source) = synced.state(of: template, inside: path) else { return ["gone"] }
        return words(source.blocks, path + [template])
      }
    }
    return words(tree, [])
  }

  @Test func shouldKeepTheLinksADuplicatedDatabaseShowedFromTheOtherSide() async throws {
    let desk = try TestDesk()
    let pages = PageWrites(desk.workspace)
    let tasks = try await pages.createDatabase(DatabaseDraft(title: "Tasks", viewName: "Table"), in: .workspace).page
    let people = try await pages.createDatabase(DatabaseDraft(title: "People", viewName: "Table"), in: .workspace).page
    let (owner, owns) = try await desk.databases.addTwoWayRelation("Owner", in: tasks, to: people, otherName: "Owns")
    let task = try await pages.createRow(in: tasks, titled: "Write")
    let ada = try await pages.createRow(in: people, titled: "Ada")
    try await desk.databases.set(.relation([ada]), of: .property(owner), in: [task])
    let copy = try await pages.duplicate(people, suffix: " 2")
    let (property, row) = try await desk.workspace.read { reads in (try reads.properties(of: copy).first, try reads.pages(in: .database(copy)).first) }
    let cells = try await desk.workspace.read { reads in try reads.cells(of: try #require(row).id) }
    #expect(property?.name == "Owns" && property?.id != owns)
    #expect(cells == [try #require(property).id: .relation([task])])
    #expect(try await desk.workspace.read { try $0.cells(of: task) } == [owner: .relation([ada])])
  }

  /// Only the far side goes along: its links lead out of what is brought, to pages the workspace it came from still has.
  @Test(arguments: [Way.pages, .markdown]) func shouldKeepTheLinksOfTheOtherSideInAFile(way: Way) async throws {
    let desk = try TestDesk()
    let pages = PageWrites(desk.workspace)
    let tasks = try await pages.createDatabase(DatabaseDraft(title: "Tasks", viewName: "Table"), in: .workspace).page
    let people = try await pages.createDatabase(DatabaseDraft(title: "People", viewName: "Table"), in: .workspace).page
    let owner = try await desk.databases.addTwoWayRelation("Owner", in: tasks, to: people, otherName: "Owns").near
    let task = try await pages.createRow(in: tasks, titled: "Write")
    let ada = try await pages.createRow(in: people, titled: "Ada")
    try await desk.databases.set(.relation([ada]), of: .property(owner), in: [task])
    let folder = try ArchiveFolder()
    let copy: PageID
    if way == .pages {
      let archive = BundleArchive(desk.workspace, appVersion: "1")
      let url = try await archive.save([people], to: folder.file("a.foliopages")).url
      copy = try #require(try await archive.bringIn(from: url).roots.first)
    } else {
      let files = try ImportDesk(seed: 9)
      let importer = Importer(desk.workspace)
      let plan = try await importer.plan([files.zip(try await Trip(desk, .database(people)).files, as: "People.zip")])
      copy = try #require(try await importer.apply(plan).roots.first)
    }
    let row = try #require(try await desk.workspace.read { reads in try reads.pages(in: .database(copy)).first }).id
    #expect(try await desk.workspace.read { reads in try reads.cells(of: row) }.map(\.value) == [.relation([task])])
  }

  @Test(arguments: Way.allCases) func shouldKeepThePictureOfAView(way: Way) async throws {
    let desk = try TestDesk()
    let picture = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13]) + Data("IHDR".utf8) + Data([0, 0, 0, 8, 0, 0, 0, 8])
    let file = try await desk.workspace.addFile(picture, name: "icon.png", type: "public.png")
    let database = try await desk.addPage("Tasks", variant: .database)
    _ = try await desk.addView("Table", of: database, .table) { $0.options.icon = .image(file.blob) }
    let other = try await bring([database], from: desk, by: way)
    let icon = try await only(ViewRecord.self, in: other).options.icon
    guard case .image(let blob)? = icon else {
      Issue.record("\(String(describing: icon))")
      return
    }
    #expect(try await other.workspace.bytes(of: blob) == picture)
  }

  @Test(arguments: Way.allCases) func shouldKeepAnIconAndACoverItDoesNotKnow(way: Way) async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("Page", [BlockBranch(Block(.paragraph, "Words"))])
    try await desk.addPage("Another", in: .page(page))
    try await desk.workspace.store.write { transaction in _ = try transaction.set(page.ref, ["icon": ["shape": "star"], "cover": ["film": "a"]]) }
    let other = try await bring([page], from: desk, by: way)
    let copy = try #require(try await other.workspace.pages(titled: "Page").first)
    #expect(copy.keptIcon.stored == ["shape": "star"] && copy.keptCover.stored == ["film": "a"])
  }

  // Random workspaces.

  /// Random pages, and between them what this suite is about.
  private static func grown(_ seed: UInt64) async throws -> TestDesk {
    var generator = SeededGenerator(seed: seed)
    let desk = try TestDesk(seed: seed + 100)
    try await desk.addPage("Page")
    _ = try await RandomWorkspace.grow(desk, using: &generator, steps: 30)
    try await desk.addPage("Another page")
    try await addBelongings(to: desk, using: &generator)
    return desk
  }

  /// Tags that views name, templates of rows, two-way relations, and reusable blocks that show one another.
  static func addBelongings(to desk: TestDesk, using generator: inout SeededGenerator) async throws {
    let writes = PageWrites(desk.workspace)
    let tags = try await desk.workspace.write { moment, transaction in
      try (0..<4).map { index in
        let tag = TagRecord(id: moment.newID(), name: "named \(index)")
        try tag.create(in: &transaction)
        return tag.id
      }
    }
    func pages() async throws -> [PageID] { try await desk.workspace.read { try PageForest(in: $0).live.filter { $0.variant == .page }.map(\.id) } }
    var databases = [PageID]()
    for index in 0..<3 {
      let place: PageContainer = generator.chance(0.5) ? .workspace : .page(generator.pick(from: try await pages()))
      let database = try await writes.createDatabase(DatabaseDraft(title: "Table \(index)", viewName: "All"), in: place).page
      databases.append(database)
      for row in 0..<3 { _ = try await writes.createRow(in: database, titled: "Row \(index) \(row)") }
      let tag = generator.pick(from: tags)
      _ = try await desk.addView("Named", of: database, .board) { view in
        view.filter = .any([.condition(FilterCondition(.tags, .contains, .tags([tag]))), .unknown(["near": .string(database.text)])])
        view.grouping = GroupingRule(.tags, hidden: [tag.text])
      }
      let template = try await desk.addTemplate("Template \(index)", title: "New", [BlockBranch(Block(.paragraph, RichText("Steps \(index)")))], for: database)
      let under = try await desk.addPage("Under \(index)")
      try await desk.workspace.write { _, transaction in try PageRecord.edit(under, in: &transaction) { $0.place = PagePlace(.page(template.root), rank: .first) } }
      if generator.chance(0.5) { try await desk.templates.setDefault(template.id, forRowsOf: database) }
    }
    for index in 0..<3 {
      let (from, to) = (generator.pick(from: databases), generator.pick(from: databases))
      let near = try await desk.databases.addTwoWayRelation("To \(index)", in: from, to: to, otherName: "From \(index)").near
      let (rows, others) = try await desk.workspace.read { reads in (try reads.pages(in: .database(from)).map(\.id), try reads.pages(in: .database(to)).map(\.id)) }
      for row in rows { try await desk.databases.set(.relation(others.filter { _ in generator.chance(0.5) }), of: .property(near), in: [row]) }
    }
    var shown = [TemplateRecord]()
    for index in 0..<4 {
      let template = try await desk.addReusable("Shown \(index)", ["Shown \(index)"])
      if let inner = shown.last, generator.chance(0.6) { _ = try await desk.synced.insert(inner.id, into: template.root) }
      shown.append(template)
      _ = try await desk.synced.insert(template.id, into: generator.pick(from: try await pages()))
    }
    for template in shown where generator.chance(0.4) { try await desk.templates.delete(template.id) }
  }

  @Test(arguments: 0..<10, [Way.backup, .pages]) func shouldBringARandomWorkspaceWhole(seed: Int, way: Way) async throws {
    let desk = try await Self.grown(UInt64(seed))
    let roots = try await desk.workspace.read { try PageForest(in: $0).roots }
    let other = try await bring(roots, from: desk, by: way)
    try await FolioReconcilerTests.expectEqualToRebuild(other.workspace.store)

    // No record of the copy names one of the original. What was in the trash is not copied, and a link to it keeps leading there.
    let own = try await desk.workspace.read { reads in
      let forest = PageForest(try reads.all(PageRecord.self), templates: Set(try reads.templates().map(\.id)))
      let bundle = try reads.bundle(of: (forest.live + forest.templated).map(\.id), scope: .only)
      var ids = Set(bundle.pages.keys.map(\.text) + bundle.tags.keys.map(\.text)).union(try reads.templates().map(\.id.text))
      for content in bundle.pages.values {
        ids.formUnion(content.blocks.placed.keys.map(\.text))
        guard let database = content.database else { continue }
        ids.formUnion(database.properties.map(\.id.text) + database.options.map(\.id.text) + database.views.map(\.id.text))
      }
      return ids
    }
    let made = String(describing: try await other.workspace.state()).lowercased()
    #expect(own.count > 40)
    #expect(own.filter { made.contains($0) } == [])

    // The original with copies where the file has them says the same.
    let gone = try await desk.workspace.read { reads in
      (try DeletedTemplates.load(in: reads).templates.map(\.id), try reads.templates().filter { $0.variant == .block }.map(\.id))
    }
    for template in gone.0 + (way == .pages ? gone.1 : []) { try await desk.templates.deleteForever(template) }
    let folder = try await other.workspace.read { try PageForest(in: $0).roots.first }
    let copies =
      way == .pages ? try await other.workspace.read { try PageForest(in: $0).roots } : try await other.workspace.read { try $0.pages(in: .page(try #require(folder))).map(\.id) }
    let (wanted, found) = (try await Self.text(desk, roots), try await Self.text(other, copies))
    #expect(wanted.differences(to: found) == [])
  }

  /// With templates by their names.
  private static func text(_ desk: TestDesk, _ roots: [PageID]) async throws -> WorkspaceText {
    var text = try await WorkspaceText(desk, roots)
    let names = try await desk.workspace.read { reads in try reads.templates().map { ($0.id.text, $0.name) } }
    text.edit { _, line in names.reduce(line) { $0.replacing($1.0, with: $1.1) } }
    return text
  }
}
