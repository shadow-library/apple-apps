import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import FolioCore

@Suite("TemplateWrites", TestTimeLimit.standard)
struct TemplateWritesTests {
  @Test func shouldMakeAnEmptyTemplateOfEachKind() async throws {
    let desk = try TestDesk()
    let page = try await desk.templates.create(.page, named: " Notes \n", icon: .symbol("note", nil))
    let database = try await desk.templates.create(.database, named: "Tasks", viewName: "All")
    let block = try await desk.templates.create(.block, named: "Footer")
    #expect(page.name == "Notes")
    let list = try await desk.workspace.read { try TemplateList.load(in: $0) }
    #expect(list.templates.map(\.id) == [page.id, database.id, block.id])
    #expect(list.pages.map(\.id) == [page.id, database.id] && list.reusableBlocks.map(\.id) == [block.id])
    #expect(try await desk.page(page.root)?.title == "")
    #expect(try await desk.page(database.root)?.variant.known == .database)
    #expect(try await desk.workspace.read { try $0.views(of: database.root) }.map(\.name) == ["All"])
    #expect(try await desk.pages().isEmpty)
    #expect(try await !desk.workspace.read { try $0.isLive(page.root) })
  }

  @Test func shouldMakeATemplateFromAPageWithNothingShared() async throws {
    let desk = try TestDesk()
    let source = try await desk.workspace.write { moment, transaction in
      let bundle = ContentBundleTests.sample(moment)
      try BundleWriter.write(bundle, at: moment, in: &transaction)
      return bundle
    }
    let root = try #require(source.roots.first)
    try await desk.editPage(root) { page in
      page.isLocked = true
      page.favorite = .first
    }
    let full = try await desk.templates.create(from: root, including: [.subpages, .rows])
    let content = try await desk.workspace.read { try TemplateContent.load(full.id, in: $0) }
    #expect(full.name == "Project" && full.variant == .page && full.database == nil)
    #expect(content.bundle.pages.values.map(\.page.title).sorted() == ["Project", "Row", "Subpage", "Tasks"])
    #expect(Set(content.bundle.pages.keys).isDisjoint(with: source.pages.keys))
    let copy = try #require(content.bundle.pages[full.root])
    #expect(!copy.page.isLocked && copy.page.favorite == nil && copy.tags == source.pages[root]?.tags)
    let row = try #require(content.bundle.pages.values.first { $0.page.title == "Row" })
    #expect(copy.blocks.roots.first.flatMap { copy.blocks[$0]?.text.targets.first } == .page(row.page.id))
    #expect(row.cells.count == 2)

    let lean = try await desk.templates.create(from: root, named: "Lean", including: [])
    let kept = try await desk.workspace.read { try TemplateContent.load(lean.id, in: $0) }.bundle
    #expect(kept.pages.values.map(\.page.title).sorted() == ["Project", "Tasks"], "a database shown in the page is part of it")
  }

  @Test func shouldOfferThePartsAPageHasAtAnyDepth() async throws {
    let desk = try TestDesk()
    func offered(_ page: PageID) async throws -> TemplateParts { try await desk.workspace.read { try TemplateParts.offered(by: page, in: $0) } }
    let root = try await desk.addPage("Root")
    let child = try await desk.addPage("Child", in: .page(root))
    #expect(try await offered(child) == [])
    #expect(try await offered(root) == .subpages)
    let database = try await desk.addPage("Tasks", in: .page(child), variant: .database)
    let row = try await desk.addPage("Row", in: .database(database))
    #expect(try await offered(root) == [.subpages, .rows])
    #expect(try await offered(row) == [])
    try await desk.pages.trash([row])
    #expect(try await offered(root) == .subpages, "a row in the trash does not go along")
    try await desk.pages.trash([child])
    #expect(try await offered(root) == [], "neither does a page in the trash")
  }

  @Test func shouldNotOfferToLeaveOutADatabaseThePageShows() async throws {
    let desk = try TestDesk()
    let root = try await desk.addPage("Root")
    let database = try await desk.pages.createDatabase(DatabaseDraft(title: "Tasks"), in: .page(root), inlineAt: BlockPosition(index: 0)).page
    func offered() async throws -> TemplateParts { try await desk.workspace.read { try TemplateParts.offered(by: root, in: $0) } }
    #expect(try await offered() == [])
    let row = try await desk.addPage("Row", in: .database(database))
    #expect(try await offered() == .rows)
    _ = try await desk.addPage("Note", in: .page(row))
    #expect(try await offered() == [.subpages, .rows])
  }

  @Test func shouldLeaveOutTheLinksOfSubpagesItLeavesOut() async throws {
    let desk = try TestDesk()
    let root = try await desk.addPage("Root")
    let child = try await desk.addPage("Child", in: .page(root))
    let elsewhere = try await desk.addPage("Elsewhere")
    try await desk.edit(root) { tree in
      for page in [child, elsewhere] {
        var attributes = BlockAttributes()
        attributes.page = page
        tree.insert([BlockBranch(Block(.pageLink, attributes: attributes))], at: BlockPosition(index: 9))
      }
    }
    let template = try await desk.templates.create(from: root, including: [])
    let tree = try await desk.blocks(of: template.root)
    #expect(tree.ordered.compactMap { tree[$0]?.attributes.page } == [elsewhere])
  }

  @Test func shouldMakeARowsTemplateFromARow() async throws {
    let desk = try TestDesk()
    let database = try await desk.addPage("Tasks", variant: .database)
    let row = try await desk.addPage("Weekly report", in: .database(database))
    let property = try await desk.workspace.write { moment, transaction in
      let property = PropertyRecord(id: moment.newID(), database: database, name: "Due", type: .date, rank: .first)
      try property.create(in: &transaction)
      try CellRecord(row: row, property: property.id, value: .text("{{today:+7d}}")).create(in: &transaction)
      return property.id
    }
    let template = try await desk.templates.create(from: row)
    #expect(template.database == database)
    let made = try await desk.runner.create(template.id, in: .database(database))
    #expect(try await desk.workspace.read { try $0.cells(of: made) } == [property: .date(DateValue(.on("2026-03-16")))])
    let given = try await desk.runner.create(template.id, in: .database(database), cells: [property: .date(DateValue(.on("2026-01-01")))])
    #expect(try await desk.workspace.read { try $0.cells(of: given) } == [property: .date(DateValue(.on("2026-01-01")))])
    let outside = try await desk.runner.create(template.id)
    #expect(try await desk.workspace.read { try $0.cells(of: outside) }.isEmpty)
    #expect(try await desk.workspace.read { try TemplateList.load(in: $0) }.templates.isEmpty)
    #expect(try await desk.workspace.read { try RowTemplates.load(for: database, in: $0) }.templates.map(\.id) == [template.id])
  }

  @Test func shouldCopyTheRowTemplatesOfADatabase() async throws {
    let desk = try TestDesk()
    let database = try await desk.addPage("Tasks", variant: .database)
    let row = try await desk.addTemplate("Bug", title: "Bug: {{today}}", for: database)
    try await desk.templates.setDefault(row.id, forRowsOf: database)
    try await desk.templates.setRecurrence(RecurrenceRule(.daily, start: .on("2026-03-01")), of: row.id)
    let template = try await desk.templates.create(from: database)
    let made = try await desk.runner.create(template.id)
    let rows = try await desk.workspace.read { try RowTemplates.load(for: made, in: $0) }
    let copy = try #require(rows.templates.first)
    #expect(rows.templates.count == 1 && copy.name == "Bug" && copy.id != row.id && rows.defaultTemplate == copy.id)
    #expect(copy.recurrence?.isPaused == true)
    #expect(try await desk.page(copy.root)?.title == "Bug: {{today}}")
    #expect(try await desk.workspace.read { try TemplateList.load(in: $0) }.templates.map(\.id) == [template.id])
  }

  @Test func shouldSaveASelectionAsAReusableBlock() async throws {
    let desk = try TestDesk()
    let (inner, outer, alone) = (Block(.bulleted, "inner"), Block(.bulleted, "outer"), Block(.paragraph, "alone"))
    let (cell, table) = (Block(.tableRow), Block(.table))
    let page = try await desk.addPage(
      "Source",
      [
        BlockBranch(alone), BlockBranch(Block(.paragraph, "not chosen")), BlockBranch(outer, [BlockBranch(inner)]),
        BlockBranch(table, [BlockBranch(cell), BlockBranch(Block(.tableRow))]),
      ])
    let template = try await desk.templates.create(fromBlocks: [cell.id, inner.id, outer.id, alone.id, .new()], of: page, named: "Parts")
    let tree = try await desk.blocks(of: template.root)
    #expect(TemplateEngineTests.outline(tree) == ["alone", "outer", "-inner", "", "-", "-"])
    #expect(Set(tree.placed.keys).isDisjoint(with: [cell.id, inner.id, outer.id, alone.id]))
    #expect(try await desk.blocks(of: page).count == 7)
    #expect(await reason { _ = try await desk.templates.create(fromBlocks: [.new()], of: page, named: "None") } == .templateNothingSelected)
  }

  @Test func shouldDuplicateRightAfterTheOriginal() async throws {
    let desk = try TestDesk()
    let first = try await desk.addTemplate("First", title: "{{q}}", [BlockBranch(Block(.paragraph, "text"))], form: [FormField(key: "q", label: "Q")])
    let last = try await desk.templates.create(.page, named: "Last")
    try await desk.templates.setRecurrence(RecurrenceRule(.daily, start: .on("2026-03-01")), of: first.id)
    let copy = try await desk.templates.duplicate(first.id, named: "First copy")
    #expect(try await desk.workspace.read { try TemplateList.load(in: $0) }.templates.map(\.id) == [first.id, copy.id, last.id])
    #expect(copy.recurrence?.isPaused == true && copy.form.map(\.key) == ["q"] && copy.root != first.root)
    #expect(try await desk.texts(of: copy.root) == ["text"])
    #expect(try await desk.page(copy.root)?.title == "{{q}}")
    try await desk.templates.move(copy.id, after: last.id)
    try await desk.templates.move(last.id, after: nil)
    #expect(try await desk.workspace.read { try TemplateList.load(in: $0) }.templates.map(\.id) == [last.id, first.id, copy.id])
  }

  @Test func shouldRefuseSettingsThatCannotWork() async throws {
    let desk = try TestDesk()
    let template = try await desk.addTemplate("Page")
    let block = try await desk.templates.create(.block, named: "Block")
    let database = try await desk.addPage("Tasks", variant: .database)
    let page = try await desk.addPage("Plain")
    let daily = RecurrenceRule(.daily, start: .on("2026-03-01"))
    let required = [FormField(key: "name", label: "Name", required: true)]
    #expect(await reason { try await desk.templates.setForm([FormField(key: "today", label: "")], of: template.id) } == .formKeyReserved)
    #expect(await reason { try await desk.templates.setRecurrence(daily, of: block.id) } == .recurrenceNotAllowed)
    #expect(
      await reason { try await desk.templates.setRecurrence(RecurrenceRule(.daily, start: .on("2026-03-02"), end: .on("2026-03-01")), of: template.id) } == .recurrenceNeverDue)
    try await desk.templates.setForm(required, of: template.id)
    #expect(await reason { try await desk.templates.setRecurrence(daily, of: template.id) } == .recurrenceNeedsDefaults)
    var paused = daily
    paused.isPaused = true
    try await desk.templates.setRecurrence(paused, of: template.id)
    try await desk.templates.setForm([FormField(key: "name", label: "Name", required: true, defaultText: "Anyone")], of: template.id)
    try await desk.templates.setRecurrence(daily, of: template.id)
    #expect(await reason { try await desk.templates.setForm(required, of: template.id) } == .recurrenceNeedsDefaults)
    #expect(await reason { _ = try await desk.templates.create(.block, named: "Row", for: database) } == .templateWrongPlace)
    #expect(await reason { _ = try await desk.templates.create(.page, named: "Row", for: page) } == .templateWrongPlace)
    #expect(await reason { try await desk.templates.setDefault(template.id, forRowsOf: database) } == .templateWrongPlace)
    #expect(await reason { try await desk.templates.setDestination(template.root, of: template.id) } == .templateWrongPlace)
    #expect(await reason { try await desk.templates.setDestination(PageID(UUID.v7()), of: template.id) } == .absent)
    try await desk.templates.delete(template.id)
    #expect(await reason { try await desk.templates.rename(template.id, to: "Gone") } == .absent)
  }

  @Test func shouldMoveATemplateBetweenADatabaseAndEverywhere() async throws {
    let desk = try TestDesk()
    let database = try await desk.addPage("Tasks", variant: .database)
    let template = try await desk.templates.create(.page, named: "Row")
    try await desk.templates.setDatabase(database, of: template.id)
    try await desk.templates.setDefault(template.id, forRowsOf: database)
    #expect(try await desk.workspace.read { try RowTemplates.load(for: database, in: $0) }.defaultTemplate == template.id)
    try await desk.templates.setDatabase(nil, of: template.id)
    #expect(try await desk.workspace.read { try RowTemplates.load(for: database, in: $0) } == RowTemplates(templates: [], defaultTemplate: nil))
  }

  @Test func shouldTakeADeletedTemplateBackWhole() async throws {
    let desk = try TestDesk()
    let template = try await desk.addTemplate("Notes", title: "N", [BlockBranch(Block(.paragraph, "text"))])
    try await desk.templates.delete(template.id)
    #expect(try await desk.workspace.read { try TemplateList.load(in: $0) }.templates.isEmpty)
    #expect(await reason { _ = try await desk.runner.create(template.id) } == .absent)
    let deleted = try await desk.workspace.read { try DeletedTemplates.load(in: $0) }.templates
    #expect(deleted.map(\.id) == [template.id] && deleted.first?.deletedAt == desk.now)
    desk.advance(by: 29 * 86_400)
    #expect(try await desk.templates.purgeExpired(by: .trusted) == 0)
    try await desk.templates.restore(template.id)
    #expect(try await desk.workspace.read { try TemplateContent.load(template.id, in: $0) }.bundle.pages[template.root]?.blocks.count == 1)
    #expect(try await desk.workspace.read { try DeletedTemplates.load(in: $0) }.templates.isEmpty)
  }

  @Test func shouldLeaveNothingOfATemplateDeletedForGood() async throws {
    let desk = try TestDesk()
    let template = try await TemplateGallery.add(.habitTracker, to: desk.workspace)
    let choice = PropertyRecord(id: .new(), database: template.root, name: "Mood", type: .select, rank: .first)
    let blocks = [Block(.paragraph, "gone"), Block(.paragraph, "stays")]
    try await desk.edit(template.root) { $0.insert(blocks.map { BlockBranch($0) }, at: BlockPosition(index: 0)) }
    try await desk.edit(template.root) { $0.remove(blocks[0].id) }
    try await desk.workspace.write { _, transaction in
      try choice.create(in: &transaction)
      for name in ["good", "bad"] { try OptionRecord(id: .new(), property: choice.id, name: name, color: .gray, rank: .first).create(in: &transaction) }
      if let view = try IndexReads(transaction).views(of: template.root).first { try ViewRecord.remove(view.id, in: &transaction) }
    }
    try await desk.workspace.write { _, transaction in
      for option in try IndexReads(transaction).options(of: choice.id) where option.name == "bad" { try OptionRecord.remove(option.id, in: &transaction) }
      try PropertyRecord.remove(choice.id, in: &transaction)
    }
    try await desk.templates.delete(template.id)
    desk.advance(by: 30 * 86_400)
    #expect(try await desk.templates.purgeExpired(by: .trusted) == 1)
    let left = try await desk.workspace.store.read { transaction in
      try FolioKind.allCases.flatMap { kind in
        try transaction.states(ofKind: kind.entityKind).filter { _, state in if case .purged(_) = state { false } else { true } }.map(\.ref)
      }
    }
    #expect(left.isEmpty)
    #expect(await reason { try await desk.templates.restore(template.id) } == .absent)
  }

  @Test func shouldLeaveATemplateThatWasTakenBackMeanwhile() async throws {
    let desk = try TestDesk()
    let footer = try await desk.addReusable("Footer", ["Thanks"])
    let page = try await desk.addPage("Page")
    try await desk.synced.insert(footer.id, into: page)
    try await desk.templates.delete(footer.id)
    let deleted = try #require(try await desk.workspace.read { try DeletedTemplates.load(in: $0) }.templates.first)
    try await desk.templates.restore(footer.id)
    #expect(try await !desk.templates.purge(footer.id, deletedAt: deleted.deletedAt))
    desk.advance(by: 60)
    try await desk.templates.delete(footer.id)
    #expect(try await !desk.templates.purge(footer.id, deletedAt: deleted.deletedAt), "it was deleted again since, which starts its days anew")
    try await desk.templates.restore(footer.id)
    #expect(try await desk.blocks(of: page).ordered.count == 1)
    #expect(try await desk.synced.block(footer.id, for: page).type == .synced)
    #expect(try await desk.texts(of: footer.root) == ["Thanks"])
  }

  @Test func shouldKeepDeletedTemplatesWhenTheTrashKeepsEverything() async throws {
    let desk = try TestDesk()
    let template = try await desk.templates.create(.page, named: "Notes")
    try await desk.workspace.write { _, transaction in _ = try SettingsRecord(trashDays: 0).save(in: &transaction) }
    try await desk.templates.delete(template.id)
    desk.advance(by: 900 * 86_400)
    #expect(try await desk.templates.purgeExpired(by: .trusted) == 0)
  }

  @Test func shouldNameThePageOfAReusableBlockLikeTheBlock() async throws {
    let desk = try TestDesk()
    let (block, page) = (try await desk.templates.create(.block, named: "Footer"), try await desk.addTemplate("Notes", title: "{{today}}"))
    for template in [block, page] { try await desk.templates.rename(template.id, to: "New\nname") }
    #expect(try await desk.page(block.root)?.title == "New name")
    #expect(try await desk.page(page.root)?.title == "{{today}}")
    #expect(try await desk.workspace.read { try TemplateList.load(in: $0) }.templates.map(\.name) == ["New name", "New name"])
  }

  @Test func shouldKeepEditsOfTwoDevices() async throws {
    let (desk, other) = (try TestDesk(), try TestDesk(seed: 2))
    let template = try await desk.templates.create(.page, named: "Notes")
    try await desk.send(to: other)
    try await desk.templates.rename(template.id, to: "Meeting")
    try await other.templates.setSummary("For meetings", of: template.id)
    try await other.templates.setForm([FormField(key: "who", label: "Who?")], of: template.id)
    try await desk.exchange(with: other)
    for device in [desk, other] {
      let merged = try await device.workspace.read { try $0.template(template.id) }
      #expect(merged?.name == "Meeting" && merged?.summary == "For meetings" && merged?.form.count == 1)
    }
  }

  @Test func shouldShowATemplateFromANewerVersionWithoutUsingIt() async throws {
    let desk = try TestDesk()
    let template = try await desk.templates.create(.page, named: "Notes")
    let newer = TemplateID(UUID.v7())
    try await desk.workspace.store.write { transaction in
      _ = try transaction.set(newer.ref, ["variant": "hologram", "root": template.root.stored, "name": "Later", "rank": "a1"])
    }
    let summary = try #require(try await desk.workspace.read { try TemplateList.load(in: $0) }.templates.last)
    #expect(summary.name == "Later" && summary.variant == nil)
    #expect(await reason { _ = try await desk.runner.create(newer) } == .templateUnsupported)
    #expect(await reason { _ = try await desk.templates.duplicate(newer, named: "Copy") } == .templateUnsupported)
    try await desk.templates.rename(newer, to: "Renamed")
    #expect(try await desk.workspace.read { try $0.template(newer) }?.variant == .unknown("hologram"))
  }
}
