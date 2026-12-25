import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import FolioCore

/// `FOLIO_UITEST_SCENARIOS_RECORD=1 swift test --package-path Packages/FolioKit --filter FolioUITestScenarioTests` rewrites the fingerprints; every other run only
/// compares.
@Suite("Folio UI test scenarios", TestTimeLimit.standard)
struct FolioUITestScenarioTests {
  @Test("should seed the same content whatever the device and its clock, and match its recorded fingerprint", arguments: FolioUITestScenario.allCases)
  func shouldMatchTheRecordedFingerprint(scenario: FolioUITestScenario) async throws {
    let first = try await Self.desk(seeded: scenario)
    let lines = try await FolioScenarioFingerprint.lines(of: first.workspace)
    let second = try await Self.desk(seeded: scenario, seed: 2, start: FolioUITestScenario.now.addingTimeInterval(3 * 86_400 + 1.5))

    #expect(try await FolioScenarioFingerprint.lines(of: second.workspace) == lines)
    let digest = FolioScenarioFingerprint.sha256(of: lines)
    let url = Fixture.url("uitest-scenarios/\(scenario.rawValue).sha256")
    if FolioScenarioFingerprint.isRecording {
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data("\(digest)\n".utf8).write(to: url, options: .atomic)
      return
    }
    let recorded = try? String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    #expect(
      recorded == digest,
      """
      The \(scenario.rawValue) scenario no longer seeds the content Fixtures/uitest-scenarios/\(scenario.rawValue).sha256 records. If the change is meant, \
      rerun with \(FolioScenarioFingerprint.recordVariable)=1 and commit the new fingerprint.
      """)
  }

  @Test func shouldFingerprintAChange() async throws {
    let desk = try await Self.desk(seeded: .workspace)
    let before = try await FolioScenarioFingerprint.lines(of: desk.workspace)
    try await PageWrites(desk.workspace).rename(Self.page("home"), to: "House")
    #expect(try await FolioScenarioFingerprint.lines(of: desk.workspace) != before)
  }

  /// A flow computes ids with `derivedID` alone, and passes the clock and the zone as launch arguments.
  @Test func shouldKeepWhatFlowsSpellOut() throws {
    #expect(Self.page("home").uuid == derivedID("com.shadow.library.foliocore.uitest", "workspace.fo_page.home"))
    #expect(FolioUITestScenario.large.id("records.board") == ViewID(derivedID("com.shadow.library.foliocore.uitest", "large.fo_view.records.board")))
    #expect(try Date("2026-06-15T08:00:00Z", strategy: .iso8601) == FolioUITestScenario.now)
    #expect(FolioUITestScenario.today.description == "2026-06-15" && FolioUITestScenario.today.isoWeekday == 1)
    let names = FolioUITestScenario.allCases.map(\.rawValue)
    #expect(names == ["onboarding", "empty", "workspace", "large", "uneven"] && names.allSatisfy(UITestName.isValid))
  }

  @Test func shouldWriteNothingWhenNothingIsAskedFor() async throws {
    for scenario in [FolioUITestScenario.onboarding, .empty] {
      let desk = try await Self.desk(seeded: scenario)
      #expect(try await desk.workspace.store.pendingChanges(limit: .max).isEmpty)
    }
  }

  @Test func shouldSeedOnlyOnce() async throws {
    let desk = try await Self.desk(seeded: .workspace)
    let before = try await desk.workspace.state()
    let changes = try await desk.workspace.store.pendingChanges(limit: .max).count
    for scenario in FolioUITestScenario.allCases { try await FolioUITestSeed(desk.workspace).seed(scenario) }
    #expect(try await desk.workspace.state() == before)
    #expect(try await desk.workspace.store.pendingChanges(limit: .max).count == changes)
  }

  @Test func shouldLeaveAnOwnersWorkspaceAlone() async throws {
    let desk = try TestDesk(start: FolioUITestScenario.now)
    let page = try await desk.addPage("Mine")
    try await FolioUITestSeed(desk.workspace).seed(.workspace)
    #expect(try await desk.workspace.read { try $0.pages(in: .workspace).map(\.id) } == [page])

    let named = try TestDesk(start: FolioUITestScenario.now)
    try await WorkspaceSettings(named.workspace).update { $0.name = "Mine" }
    try await FolioUITestSeed(named.workspace).seed(.large)
    #expect(try await named.workspace.read { try $0.pages(in: .workspace).isEmpty })
  }

  @Test func shouldRefuseAWorkspaceWithoutFiles() async throws {
    let workspace = FolioWorkspace(try FolioStore.openInMemory())
    await #expect(throws: FolioError.self) { try await FolioUITestSeed(workspace).seed(.workspace) }
    #expect(try await workspace.store.pendingChanges(limit: .max).isEmpty)
  }

  @Test func shouldHoldEveryBlockTypeInAPlaceItMayBe() async throws {
    let desk = try await Self.desk(seeded: .workspace)
    let trees = try await desk.workspace.read { reads in try reads.all(PageRecord.self).map { try reads.blocks(of: $0.id) } }
    for tree in trees {
      for (id, entry) in tree.placed { #expect(tree.allows(entry.block.type, under: entry.parent), "\(tree.page) \(id)") }
    }
    let every = try #require(trees.first { $0.page == Self.page("every-block") })
    let types = Set(every.placed.values.compactMap(\.block.type.known))
    #expect(Set(BlockType.allCases).subtracting(types) == [.conditional])
    #expect(trees.contains { tree in tree.page == Self.page("visit-notes") && tree.placed.values.contains { $0.block.type == .conditional } })
    let marks = every[Self.scenario.id("every-block.paragraph")]?.text.spans.map(\.style.marks) ?? []
    #expect(marks.reduce(into: TextMarks()) { $0.formUnion($1) } == [.bold, .italic, .underline, .strikethrough, .code])
  }

  @Test func shouldPointOnlyAtWhatIsThere() async throws {
    let desk = try await Self.desk(seeded: .workspace)
    try await desk.workspace.read { reads in
      let pages = try reads.all(PageRecord.self)
      let ids = Set(pages.map(\.id))
      for page in pages {
        let references = try PageReferences.load(from: page.id, in: reads)
        #expect(references.all.allSatisfy { $0.page != nil }, "\(page.title) points at a page that is not there")
        #expect(page.place.container.parent.map(ids.contains) ?? true)
        let tree = try reads.blocks(of: page.id)
        for block in tree.placed.values.map(\.block) {
          if let view = block.attributes.view { #expect(try reads.view(view)?.database == block.attributes.page) }
          if let template = block.attributes.template { #expect(try reads.template(template)?.variant.known == .block) }
          for case .block(let page, let target) in block.text.targets { #expect(try reads.blocks(of: page).contains(target)) }
        }
        for tag in try reads.pageTags(of: page.id) { #expect(try reads.tag(tag.tag) != nil) }
      }
      for cell in try reads.all(CellRecord.self) {
        let property = try #require(try reads.property(cell.property))
        #expect(try reads.page(cell.row)?.place.container == .database(property.database))
        let options = Set(try reads.options(of: property.id).map(\.id))
        switch cell.value {
        case .option(let id): #expect(options.contains(id))
        case .options(let ids): #expect(options.isSuperset(of: ids))
        default: #expect(CellConversion.value(of: cell.value, as: try #require(property.type.known), pageTitle: { _ in "" }) != .empty)
        }
      }
    }
    let health = try await WorkspaceHealth(desk.workspace).check()
    #expect(!health.needsRepair && health.unreadable.isEmpty && health.orphanedBlocks == 0 && health.looseBlocks == 0 && health.missingFiles == 0)
  }

  @Test func shouldHoldNestedPagesFavoritesTagsAndLinks() async throws {
    let desk = try await Self.desk(seeded: .workspace)
    let tree = try await desk.workspace.read { try SidebarTree.load(in: $0) }
    #expect(tree.favorites.map(\.id) == [Self.page("home"), Self.page("garden-redesign")])
    #expect(tree.roots.map(\.title) == ["Home", "Projects", "Trip Plan", "Shopping List", "House Rules", "Every Block", "Tasks", "People"])
    #expect(tree.ancestors(of: Self.page("shade-corner")) == ["projects", "garden-redesign", "plant-list"].map(Self.page))
    let garden = try #require(try await desk.workspace.read { try PageHeader.load(Self.page("garden-redesign"), in: $0) })
    #expect(garden.tags.map(\.name).sorted() == ["outdoors", "planning"])
    #expect(garden.children.map(\.isInBody) == [true, false])
    let links = try await desk.workspace.read { try Backlinks.load(to: Self.page("garden-redesign"), in: $0) }
    #expect(Set(links.groups.map(\.page.id)) == [Self.page("home"), Self.page("plant-list")])
    let unlinked = try await desk.workspace.read { try Backlinks.unlinkedMentions(of: Self.page("garden-redesign"), in: $0) }
    #expect(unlinked.map(\.page.id) == [Self.page("shopping-list")])
    let found = try await WorkspaceSearch(desk.workspace).search(SearchQuery("lavender"))
    #expect(Set(found.hits.map(\.page.id)) == Set(["garden-redesign", "plant-list", "budget-notes"].map(Self.page)))
    let rules = try await desk.workspace.read { try PageHeader.load(Self.page("house-rules"), in: $0) }
    #expect(rules?.isEditable == false)
    let trash = try await desk.workspace.read { try TrashList.load(in: $0) }
    #expect(trash.items.map(\.id) == [Self.page("old-ideas")])
    #expect(trash.items.allSatisfy { $0.hasHome && $0.insideCount == 0 })
  }

  @Test func shouldKeepTheFilesBytes() async throws {
    let desk = try await Self.desk(seeded: .workspace)
    let tree = try await desk.blocks(of: Self.page("every-block"))
    let picture = try #require(tree[Self.scenario.id("every-block.image")]?.attributes.file)
    let list = try #require(tree[Self.scenario.id("every-block.file")]?.attributes.file)
    #expect(try await desk.workspace.bytes(of: picture.blob) == UITestFiles.pictureData)
    #expect(try await desk.workspace.bytes(of: list.blob) == UITestFiles.listData)
    #expect(picture.width == 240 && picture.height == 160 && picture.bytes == UITestFiles.pictureData.count)
  }

  @Test func shouldShowEveryPropertyTypeAndLayout() async throws {
    let desk = try await Self.desk(seeded: .workspace)
    let content = try await desk.workspace.read { try $0.databaseContent(of: Self.page("tasks")) }
    #expect(Set(content.properties.compactMap(\.type.known)) == Set(PropertyType.allCases) && content.properties.count == PropertyType.allCases.count)
    #expect(content.views.compactMap(\.layout.known) == ViewLayout.allCases)

    let table = try await Self.snapshot(of: "tasks", "table", in: desk)
    #expect(table.rows.count == 12 && table.fields.filter(\.isVisible).count == 17)
    let order = try #require(table.rows.first)
    #expect(order.title == "Order the Plants" && order[Self.field("tasks.help")] == .empty && order[Self.field("tasks.total")] == .number(240))
    let gate = try #require(table.rows.first { $0.id == Self.page("fix-gate") })
    #expect(gate[Self.field("tasks.help")] == .number(220) && gate[Self.field("tasks.total")] == .number(265))
    #expect(!table.rows.flatMap { row in table.fields.map { row[$0.key] } }.contains { if case .error = $0 { true } else { false } })

    let board = try await Self.snapshot(of: "tasks", "board", in: desk)
    #expect(board.groups.map(\.rows.count) == [6, 2, 3, 1])
    let list = try await Self.snapshot(of: "tasks", "list", in: desk)
    #expect(list.rows.map(\.title).prefix(3) == ["Fix the Gate", "Call the Plumber", "Order the Plants"] && list.rows.count == 9)
    let calendar = try await Self.snapshot(of: "tasks", "calendar", in: desk)
    #expect(calendar.datedRows().dated.count == 10 && calendar.datedRows().undated == [Self.page("clean-gutters"), Self.page("plan-menu")])
    let people = try await Self.snapshot(of: "people", "table", in: desk)
    let clara = try #require(people.rows.first { $0.id == Self.page("clara") })
    #expect(clara[Self.field("people.tasks")] == .pages([Self.page("call-plumber"), Self.page("fix-gate")]))
  }

  @Test func shouldKeepTwoVersionsAndOneConflict() async throws {
    let desk = try await Self.desk(seeded: .workspace)
    let page = Self.page("trip-plan")
    let list = try await desk.workspace.read { try VersionList.load(page, in: $0) }
    #expect(list.versions.map(\.name) == ["Before booking", nil] && list.versions.map(\.id) == [Self.scenario.id("trip-plan.named"), Self.scenario.id("trip-plan.automatic")])
    let versions = VersionWrites(desk.workspace)
    let diff = try await versions.changes(since: Self.scenario.id("trip-plan.named"))
    #expect(diff.tree.count(.added) == 2 && diff.tree.count(.removed) == 1 && diff.tree.count(.changed) == 1)
    _ = try await versions.restore(Self.scenario.id("trip-plan.automatic"))
    #expect(try await desk.workspace.read { try $0.page(page)?.title } == "Trip")

    let conflicts = try await desk.workspace.read { try ConflictList.load(in: $0) }
    let conflict = try #require(conflicts.items.first)
    #expect(conflicts.items.count == 1 && conflict.id == Self.scenario.id("shopping-list.milk") && conflict.current == "Oat milk, two cartons")
    #expect(try await ConflictWrites(desk.workspace).resolve([conflict.id], .keepBoth) == 1)
    #expect(try await desk.blocks(of: Self.page("shopping-list")).count == 4)
  }

  @Test func shouldHoldTemplatesThatWork() async throws {
    let desk = try await Self.desk(seeded: .workspace)
    let list = try await desk.workspace.read { try TemplateList.load(in: $0) }
    #expect(list.pages.map(\.name) == ["Visit Notes", "Weekly Review"] && list.reusableBlocks.map(\.name) == ["Contact Details"])
    for summary in list.templates {
      let detail = try #require(try await desk.workspace.read { try TemplateDetail.load(summary.id, in: $0) })
      #expect(detail.inspection.isClean && detail.recurrenceProblem == nil, "\(summary.name)")
    }
    let visit = try #require(list.pages.first)
    #expect(try await desk.workspace.read { try $0.template(visit.id)?.form.map(\.type) ?? [] }.count == Set(FormFieldType.allCases).count)
    let runner = TemplateRunner(desk.workspace, language: .english)
    let answers: FormAnswers = ["title": .text("The new gate"), "follow_up": .flag(true), "place": .text("By phone")]
    let made = try await runner.create(visit.id, answers: answers)
    let texts = try await desk.blocks(of: made).ordered.count
    #expect(texts == 6)
    let synced = try await desk.workspace.read { try SyncedContent.load(on: Self.page("every-block"), in: $0) }
    guard case .shown(let source) = synced.state(of: Self.scenario.id("contact-details")) else {
      Issue.record("The synced block shows nothing")
      return
    }
    #expect(source.blocks.count == 2)
  }

  /// What the app does by itself at launch, under the scenario's clock, must not change what a flow finds.
  @Test func shouldStandStillUnderUpkeep() async throws {
    let desk = try await Self.desk(seeded: .workspace)
    let before = try await FolioScenarioFingerprint.lines(of: desk.workspace)
    let upkeep = WorkspaceUpkeep(
      desk.workspace, recurring: { try await RecurringTemplates($0, language: .english).run().made.count },
      trash: { try await PageWrites($0).expireTrash(by: .trusted).pages + TemplateWrites($0).purgeExpired(by: .trusted) })
    let report = try #require(await upkeep.run())
    #expect(report.failures.isEmpty)
    #expect(try await FolioScenarioFingerprint.lines(of: desk.workspace) == before)
    #expect(try await StarterContent.add(to: desk.workspace) == nil)
  }

  @Test func shouldSeedALargeWorkspaceToScrollAndSearch() async throws {
    let desk = try await Self.desk(seeded: .large)
    let statistics = try await desk.workspace.read { try WorkspaceStatistics.load(in: $0) }
    #expect(statistics.folders == 10 && statistics.pages == 991 && statistics.databases == 1 && statistics.rows == 2000)
    let large = FolioUITestScenario.large
    #expect(try await desk.blocks(of: large.id("long-page")).count == 500)
    let search = WorkspaceSearch(desk.workspace)
    let hidden = try await search.search(SearchQuery(UITestLargeWorkspace.needle)).hits
    #expect(hidden.map(\.page.id) == [large.id("page-07-4-08")] && hidden.first?.page.title == "Station Visitors, August")
    let numbered = try await search.search(SearchQuery("0042")).hits
    #expect(numbered.map(\.page.id) == [large.id("record-0042")] && numbered.first?.page.title == "Repair the shelves 0042")
    #expect(try await search.search(SearchQuery("delivery")).hits.count > 20)
    let context = DatabaseContext(desk.workspace.moment(), firstWeekday: 1)
    let records = try await desk.workspace.read { try DatabaseSnapshot.load(large.id("records"), context: context, in: $0) }
    #expect(records?.rows.count == 2000 && records?.rows.first?.id == large.id("record-0001"))
  }

  @Test("should seed the uneven page as the only one of its workspace")
  func shouldSeedOneUnevenPage() async throws {
    let desk = try await Self.desk(seeded: .uneven)
    let pages = try await desk.workspace.read { try $0.pages(in: .workspace).map(\.id) }
    #expect(pages == [Self.unevenPage])
  }

  @Test("should begin the uneven page with a short text to write in")
  func shouldBeginTheUnevenPageWithAText() async throws {
    let tree = try await Self.unevenTree()
    #expect(tree.roots.first.flatMap { tree[$0]?.text.plain } == "The north wall was painted")
  }

  @Test("should give the uneven page few enough headings to be chosen without scrolling the outline")
  func shouldKeepTheUnevenPagesOutlineShort() async throws {
    let outline = PageOutline(of: try await Self.unevenTree())
    #expect(outline.entries.map(\.title) == ["Cellar", "Kitchen", "Hall", "Attic", "Roof", "Repairs"])
  }

  @Test("should mix what is high and low on the uneven page")
  func shouldMixHighAndLowBlocksOnTheUnevenPage() async throws {
    let types = Set(try await Self.unevenTree().placed.values.compactMap(\.block.type.known))
    #expect(types == [.paragraph, .heading2, .image, .table, .tableRow, .code, .todo, .divider, .file])
  }

  @Test func shouldDateEverythingBeforeTheScenariosNow() async throws {
    let now = Int64(FolioUITestScenario.now.timeIntervalSince1970 * 1000)
    for scenario in [FolioUITestScenario.workspace, .large, .uneven] {
      let desk = try await Self.desk(seeded: scenario)
      let pages = try await desk.workspace.read { try $0.all(PageRecord.self) }
      #expect(pages.allSatisfy { $0.createdAt <= $0.editedAt && $0.editedAt < now && $0.trashedAt ?? 0 < now })
    }
  }

  private static let scenario = FolioUITestScenario.workspace

  private static let unevenPage: PageID = FolioUITestScenario.uneven.id("house-book")

  private static func unevenTree() async throws -> BlockTree { try await desk(seeded: .uneven).blocks(of: unevenPage) }
  private static func page(_ key: String) -> PageID { scenario.id(key) }
  private static func field(_ key: String) -> FieldKey { .property(scenario.id(key)) }

  private static func desk(seeded scenario: FolioUITestScenario, seed: UInt64 = 1, start: Date = FolioUITestScenario.now) async throws -> TestDesk {
    let desk = try TestDesk(seed: seed, start: start)
    try await FolioUITestSeed(desk.workspace).seed(scenario)
    return desk
  }

  private static func snapshot(of database: String, _ view: String, in desk: TestDesk) async throws -> DatabaseSnapshot {
    let context = DatabaseContext(desk.workspace.moment(), firstWeekday: 1, formulas: FormulaEngine.compile)
    let snapshot = try await desk.workspace.read { try DatabaseSnapshot.load(page(database), view: scenario.id("\(database).\(view)"), context: context, in: $0) }
    return try #require(snapshot)
  }
}
