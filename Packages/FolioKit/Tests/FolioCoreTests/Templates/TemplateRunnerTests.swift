import Foundation
import ShadowCore
import Testing

@testable import FolioCore

@Suite("TemplateRunner", TestTimeLimit.standard)
struct TemplateRunnerTests {
  static func line(_ text: RichText, id: BlockID = .new()) -> BlockBranch { BlockBranch(Block(id: id, .paragraph, text)) }

  @Test func shouldMakeAPageAsItsPreviewShowsIt() async throws {
    let desk = try TestDesk()
    let folder = try await desk.addPage("Projects", variant: .folder)
    let before = try await desk.addPage("First", in: .page(folder))
    let template = try await desk.addTemplate(
      "Notes", title: "{{title}} in {{parent}}", [Self.line("With {{who}} on {{today}}"), Self.line("at {{time}}")], form: [FormField(key: "who", label: "Who?", required: true)])
    let answers: FormAnswers = ["title": .text("Budget"), "who": .text("Ada")]
    let preview = try await desk.runner.preview(template.id, answers: answers, in: .page(folder))
    #expect(try await desk.pages(in: .page(folder)).map(\.id) == [before], "a preview writes nothing")
    let made = try await desk.runner.create(template.id, answers: answers, in: .page(folder))
    let page = try #require(try await desk.page(made))
    #expect(page.title == "Budget in Projects" && page.title == preview.roots.first.flatMap { preview.pages[$0]?.page.title })
    #expect(page.createdAt == desk.workspace.moment().millis && page.icon == template.icon)
    #expect(try await desk.pages(in: .page(folder)).map(\.id) == [before, made])
    let blocks = try await desk.blocks(of: made)
    #expect(blocks.ordered.compactMap { blocks[$0]?.text.plain } == ["With Ada on March 9, 2026", "at 9:00 AM"])
    #expect(blocks.roots.first.flatMap { blocks[$0] }?.text.targets == [.date(DateValue(.on("2026-03-09")))])
    #expect(try await desk.texts(of: template.root) == ["With {{who}} on {{today}}", "at {{time}}"], "the template stays as it is")
    #expect(await reason { _ = try await desk.runner.create(template.id) } == .answerRequired)
    #expect(try await desk.runner.preview(template.id).roots.count == 1)
  }

  @Test func shouldTakeOnlyPlacesThatFit() async throws {
    let desk = try TestDesk()
    let page = try await desk.addTemplate("Page")
    let database = try await desk.templates.create(.database, named: "Tasks")
    let block = try await desk.addReusable("Footer", ["-"])
    let tasks = try await desk.addPage("Tasks", variant: .database)
    let plain = try await desk.addPage("Plain")
    #expect(await reason { _ = try await desk.runner.create(block.id) } == .templateWrongVariant)
    #expect(await reason { _ = try await desk.runner.create(database.id, in: .database(tasks)) } == .templateWrongPlace)
    #expect(await reason { _ = try await desk.runner.create(page.id, in: .page(tasks)) } == .templateWrongPlace)
    #expect(await reason { _ = try await desk.runner.create(page.id, in: .database(plain)) } == .templateWrongPlace)
    #expect(await reason { _ = try await desk.runner.create(page.id, in: .template(block.id)) } == .templateWrongPlace)
    #expect(await reason { _ = try await desk.runner.create(page.id, in: .page(PageID(UUID.v7()))) } == .absent)
    #expect(await reason { _ = try await desk.runner.insert(database.id, into: plain) } == .templateWrongVariant)
    #expect(await reason { _ = try await desk.runner.insert(block.id, into: tasks) } == .templateWrongPlace)
    try await desk.editPage(plain) { $0.isLocked = true }
    #expect(await reason { _ = try await desk.runner.insert(block.id, into: plain) } == .templatePageLocked)
    #expect(await reason { _ = try await desk.synced.insert(block.id, into: plain) } == .templatePageLocked)
    try await desk.editPage(plain) { $0.trashedAt = 1 }
    #expect(await reason { _ = try await desk.runner.create(page.id, in: .page(plain)) } == .templateWrongPlace)
  }

  @Test func shouldSayWhenTheContentHasNotArrived() async throws {
    let desk = try TestDesk()
    let template = TemplateRecord(id: TemplateID(UUID.v7()), variant: .page, root: PageID(UUID.v7()), name: "Early", rank: .first)
    try await desk.workspace.write { _, transaction in try template.create(in: &transaction) }
    #expect(await reason { _ = try await desk.runner.create(template.id) } == .templateContentAbsent)
    #expect(await reason { _ = try await desk.workspace.read { try TemplateDetail.load(template.id, in: $0) } } == .templateContentAbsent)
  }

  @Test func shouldPutBlocksAfterALineOrTheTableItIsIn() async throws {
    let desk = try TestDesk()
    let block = try await desk.addReusable("Two", ["one {{title}}", "two"])
    let (first, row, inner) = (BlockID.new(), Block(.tableRow), BlockID.new())
    let page = try await desk.addPage(
      "Here",
      [Self.line("first", id: first), BlockBranch(Block(.table), [BlockBranch(row)]), BlockBranch(Block(.toggle, "toggle"), [Self.line("inner", id: inner)]), Self.line("last")])
    let made = try await desk.runner.insert(block.id, into: page, after: first)
    #expect(made.count == 2)
    #expect(try await desk.texts(of: page) == ["first", "one Here", "two", "", "", "toggle", "inner", "last"])
    try await desk.runner.insert(block.id, into: page, after: row.id)
    #expect(try await desk.texts(of: page) == ["first", "one Here", "two", "", "", "one Here", "two", "toggle", "inner", "last"])
    try await desk.runner.insert(block.id, into: page, after: inner)
    let tree = try await desk.blocks(of: page)
    #expect(TemplateEngineTests.outline(tree).suffix(5) == ["toggle", "-inner", "-one Here", "-two", "last"])
    try await desk.runner.insert(block.id, into: page)
    #expect(try await desk.texts(of: page).suffix(3) == ["last", "one Here", "two"])
    #expect(try await desk.texts(of: page).count == 14)
  }

  @Test func shouldStartAnEmptyPageFromATemplate() async throws {
    let desk = try TestDesk()
    let template = try await desk.addTemplate("Notes", title: "Notes {{year}}", [Self.line("on {{title}}")])
    try await desk.editPage(template.root) { page in
      page.icon = .symbol("star", nil)
      page.cover = .color(.blue)
    }
    let child = try await desk.addPage("Child of {{title}}", in: .page(template.root))
    try await desk.edit(template.root) { $0.insert([Self.line(RichText("child", InlineStyle(target: .page(child))))], at: BlockPosition(index: 1)) }
    let empty = try await desk.addPage("")
    try await desk.runner.insert(template.id, into: empty)
    let filled = try #require(try await desk.page(empty))
    #expect(filled.title == "Notes 2026" && filled.icon == .symbol("star", nil) && filled.cover == .color(.blue))
    #expect(try await desk.texts(of: empty) == ["on Notes 2026", "child"])
    let subpage = try #require(try await desk.pages(in: .page(empty)).first)
    #expect(subpage.title == "Child of Notes 2026" && subpage.id != child)
    let tree = try await desk.blocks(of: empty)
    #expect(tree.roots.last.flatMap { tree[$0] }?.text.targets == [.page(subpage.id)])

    let named = try await desk.addPage("My own", [Self.line("text")])
    try await desk.editPage(named) { $0.icon = .symbol("moon", nil) }
    let blocks = try await desk.runner.blocks(of: template.id, for: named)
    #expect(blocks.map(\.block.text.plain) == ["on My own", "child"])
    #expect(try await desk.texts(of: named) == ["text"], "the editor puts the blocks in")
    let kept = try #require(try await desk.page(named))
    #expect(kept.title == "My own" && kept.icon == .symbol("moon", nil) && kept.cover == .color(.blue))
    #expect(try await desk.pages(in: .page(named)).count == 1)
  }

  @Test func shouldGiveARowThePropertiesTheTemplateDoesNotKnow() async throws {
    let desk = try TestDesk()
    let made = try await desk.runner.create(try await TemplateGallery.add(.taskTracker, to: desk.workspace).id)
    let properties = try await desk.workspace.read { try $0.properties(of: made) }
    let status = try #require(properties.first)
    let options = try await desk.workspace.read { try $0.options(of: status.id) }
    let template = try await desk.addTemplate("Bug", title: "Bug", for: made)
    let due = try #require(properties.first { $0.type == .date })
    try await desk.workspace.write { _, transaction in
      try CellRecord(row: template.root, property: due.id, value: .text("{{today:+2d}}")).create(in: &transaction)
      try CellRecord(row: template.root, property: status.id, value: .option(options[0].id)).create(in: &transaction)
    }
    let row = try await desk.runner.create(template.id, in: .database(made), cells: [status.id: .option(options[2].id)])
    #expect(try await desk.workspace.read { try $0.cells(of: row) } == [due.id: .date(DateValue(.on("2026-03-11"))), status.id: .option(options[2].id)])
  }
}

/// The edits of shared code that templates need.
@Suite("Bundles of templates", TestTimeLimit.quick)
struct TemplateBundleTests {
  @Test func shouldNotWriteSettingsAtTheirDefault() async throws {
    var attributes = BlockAttributes()
    attributes.color = .red
    attributes.caption = "a"
    attributes.hasHeaderRow = true
    attributes.color = nil
    attributes.caption = ""
    attributes.hasHeaderRow = false
    #expect(attributes.members.isEmpty)
    var layout = PageLayout()
    layout.font = .serif
    layout.usesSmallText = true
    layout.font = .sans
    layout.usesSmallText = false
    #expect(layout.members.isEmpty)
    var options = ViewOptions()
    options.calculations = [.title: .countAll]
    options.calculations = [:]
    #expect(options.members.isEmpty)
    // A page made later on another device must not write over an edit with a setting nobody chose.
    let block = BlockRecord(id: .new(), place: BlockPlace(page: PageID(UUID.v7()), rank: .first), type: .known(.paragraph))
    #expect(Set(block.members.values.keys) == ["place", "type"])
  }

  @Test func shouldGiveTheSameIDsToTheSameContentOnTwoDevices() {
    let content = TemplateGallery.content(of: .habitTracker, on: .on("2026-03-09"))
    let day = CivilDate.on("2026-03-09")
    func copy(_ bundle: ContentBundle) -> ContentBundle { bundle.renamed(BundleIDs(renaming: bundle) { TemplateIDs.copy(of: $0, of: content.template.id, on: day) }) }
    #expect(copy(content.bundle) == copy(content.bundle))
    // A device that has not seen one line yet still gives the others the same ids.
    var fewer = content.bundle
    let rows = fewer.rows(of: content.template.root)
    for row in rows { fewer.pages[row.page.id] = nil }
    #expect(!rows.isEmpty && Set(copy(fewer).pages.keys).isSubset(of: copy(content.bundle).pages.keys))
  }

  @Test func shouldKeepTheDefaultTemplateOfACopiedDatabase() async throws {
    let content = TemplateGallery.content(of: .habitTracker, on: .on("2026-03-09"))
    let copy = content.bundle.renamed { UUID.v7() }
    let chosen = copy.roots.first.flatMap { copy.pages[$0]?.page.layout.defaultTemplate }
    #expect(chosen != nil && chosen == copy.templates.first?.id && chosen != content.bundle.templates.first?.id)
    var page = PageRecord(id: PageID(UUID.v7()), createdAt: 1, title: "", place: PagePlace(.workspace, rank: .first))
    page.layout.defaultTemplate = content.template.id
    #expect(page.members.values["layout"]?["default_template"] == .string(content.template.id.text))
    page.layout.defaultTemplate = nil
    #expect(!page.members.values.keys.contains("layout"))
  }

  @Test func shouldReadTheStartingValuesOfARowTemplate() async throws {
    let desk = try TestDesk()
    let template = try await desk.addTemplate("Row", for: try await desk.addPage("Tasks", variant: .database))
    let property = PropertyID(UUID.v7())
    try await desk.workspace.write { _, transaction in try CellRecord(row: template.root, property: property, value: .text("a")).create(in: &transaction) }
    #expect(try await desk.workspace.read { try $0.bundle(of: [template.root]) }.pages[template.root]?.cells == [property: .text("a")])
  }
}
