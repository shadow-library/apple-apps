import Foundation
import ShadowCore
import Testing

@testable import FolioCore

@Suite("TemplateEngine", TestTimeLimit.quick)
struct TemplateEngineTests {
  static func content(_ title: String, _ branches: [BlockBranch], form: [FormField] = []) -> TemplateContent {
    let (id, root) = (TemplateID(UUID.v7()), PageID(UUID.v7()))
    var page = PageRecord(id: root, createdAt: 5, title: title, icon: .emoji("x"), place: PagePlace(.template(id), rank: .first))
    page.isLocked = true
    page.trashedAt = 9
    let template = TemplateRecord(id: id, variant: .page, root: root, name: "T", form: form, rank: .first)
    return TemplateContent(template, bundle: ContentBundle(roots: [root], pages: [root: PageContent(page, blocks: BlockTree(root, branches))]))
  }

  static func section(_ condition: TemplateCondition?, _ children: BlockBranch...) -> BlockBranch {
    var attributes = BlockAttributes()
    attributes.condition = condition
    return BlockBranch(Block(.conditional, attributes: attributes), children)
  }

  static func line(_ text: RichText, _ children: BlockBranch...) -> BlockBranch { BlockBranch(Block(.bulleted, text), children) }

  static func made(_ content: TemplateContent, _ answers: FormAnswers = [:], _ context: TemplateContext = .sample) throws -> PageContent {
    let bundle = TemplateEngine.instantiate(content, answers: answers, in: context) { _ in UUID.v7() }
    return try #require(bundle.roots.first.flatMap { bundle.pages[$0] })
  }

  /// The texts as an outline, a level of nesting as a dash.
  static func outline(_ tree: BlockTree) -> [String] {
    tree.ordered.map { String(repeating: "-", count: tree.ancestors(of: $0).count) + (tree[$0]?.text.plain ?? "") }
  }

  @Test func shouldKeepSectionsThatHoldAndDropTheOthers() throws {
    let content = Self.content(
      "",
      [
        Self.line("first"),
        Self.section(
          TemplateCondition(key: "kind", .equals, "Client"), Self.line("client", Self.line("{{kind}}")),
          Self.section(TemplateCondition(key: "budget", .equals, "true"), Self.line("budget")),
          Self.section(TemplateCondition(key: "budget", .equals, "no"), Self.line("no budget"), Self.section(TemplateCondition(key: "x", .isAnswered), Self.line("never")))),
        Self.line("parent", Self.section(TemplateCondition(key: "kind", .notEquals, "Client"), Self.line("other")), Self.line("last child")), Self.line("last"),
      ], form: [FormField(key: "kind", label: "Kind"), FormField(key: "budget", label: "Budget", type: .toggle)])
    #expect(try Self.outline(Self.made(content, ["kind": .text("client")]).blocks) == ["first", "client", "-client", "no budget", "parent", "-last child", "last"])
    #expect(
      try Self.outline(Self.made(content, ["kind": .text("Client"), "budget": .flag(true)]).blocks) == ["first", "client", "-Client", "budget", "parent", "-last child", "last"])
    #expect(try Self.outline(Self.made(content).blocks) == ["first", "parent", "-other", "-last child", "last"])
  }

  @Test(arguments: [
    (TemplateCondition(key: "count", .equals, "2.50"), true), (TemplateCondition(key: "count", .equals, "3"), false), (TemplateCondition(key: "day", .equals, "2026-03-10"), true),
    (TemplateCondition(key: "client", .contains, "ACME"), true), (TemplateCondition(key: "client", .contains, "nobody"), false),
    (TemplateCondition(key: "gift", .isAnswered), false),
    (TemplateCondition(key: "gift", .notEquals, "true"), true), (TemplateCondition(key: "nobody", .isNotAnswered), true), (TemplateCondition(key: "nobody", .equals, "x"), false),
    (TemplateCondition(key: "weekday", .equals, "monday"), true), (TemplateCondition(key: "client", .isAnswered), true),
  ])
  func shouldCompareAnswersByTheirType(_ condition: TemplateCondition, _ holds: Bool) throws {
    let form = [
      FormField(key: "count", label: "", type: .number), FormField(key: "day", label: "", type: .date), FormField(key: "client", label: ""),
      FormField(key: "gift", label: "", type: .toggle),
    ]
    let content = Self.content("", [Self.section(condition, Self.line("kept"))], form: form)
    let answers: FormAnswers = ["count": .text("2.5"), "day": .date(DateValue(.on("2026-03-10"), minute: 60)), "client": .text("Acme Inc.")]
    #expect(try Self.made(content, answers).blocks.isEmpty != holds)
  }

  @Test func shouldKnowADaysNameInEnglishAndInTheOwnersLanguage() {
    var context = TemplateContext.sample
    context.language.weekdays[0] = "Montag"
    let resolver = TemplateResolver(form: [], answers: [:], context: context)
    for name in ["Montag", "monday"] { #expect(resolver.holds(TemplateCondition(key: "weekday", .equals, name))) }
    #expect(!resolver.holds(TemplateCondition(key: "weekday", .equals, "Tuesday")) && !resolver.holds(TemplateCondition(key: "weekday", .notEquals, "Monday")))
    #expect(!resolver.holds(TemplateCondition(key: "today", .equals, "Monday")))
  }

  @Test func shouldKeepASectionWhoseConditionCannotBeRead() throws {
    var newer = Self.section(nil, Self.line("newer"))
    newer.block.attributes.members["condition"] = ["key": "a", "is": "smells_like"]
    #expect(try Self.outline(Self.made(Self.content("", [newer, Self.section(nil, Self.line("unset"))])).blocks) == ["newer", "unset"])
  }

  @Test func shouldLeaveALineInAColumnWhoseSectionGoes() throws {
    let dropped = Self.section(TemplateCondition(key: "a", .isAnswered), Self.line("gone"))
    let columns = BlockBranch(Block(.columns), [BlockBranch(Block(.column), [dropped]), BlockBranch(Block(.column), [Self.line("stays")])])
    let made = try Self.made(Self.content("", [columns])).blocks
    let lines = made.children(of: made.roots.first).map { made.children(of: $0).compactMap { made[$0] } }
    #expect(lines.map { $0.map(\.type) } == [[.known(.paragraph)], [.known(.bulleted)]])
  }

  @Test func shouldLeaveContentWithoutVariablesAsItIs() throws {
    var attributes = BlockAttributes()
    attributes.members = ["later": "x", "caption": [["t": "{ }", "m": "b"]]]
    let unknown = Block(id: .new(), type: .unknown("hologram"), text: "{ not } a {variable}", attributes: attributes, isChecked: true)
    let content = Self.content("Plain { title }", [BlockBranch(unknown), Self.line("a", Self.line("b", Self.line("c"))), Self.line("d")])
    let made = try Self.made(content)
    let source = try #require(content.bundle.pages[content.template.root])
    #expect(made.page.title == source.page.title && Self.outline(made.blocks) == Self.outline(source.blocks))
    let copy = try #require(made.blocks.roots.first.flatMap { made.blocks[$0] })
    #expect(copy == unknown.copy(id: copy.id))
    #expect(!made.page.isLocked && made.page.trashedAt == nil && made.page.createdAt == 1_000)
  }

  @Test(
    arguments: [
      ("", [:], ""), ("Notes", [:], "Notes"), ("Notes", ["title": .text("Budget\n talk ")], "Budget  talk"),
      ("{{title}}, {{today|yyyy}}", ["title": .text("Budget")], "Budget, 2026"),
      ("{{title}}", [:], ""), ("{{client}} notes", ["client": .text("Acme")], "Acme notes"), ("Notes", ["title": .text(" ")], "Notes"), ("{{TITLE}}!", ["Title": .text("A")], "A!"),
    ] as [(String, FormAnswers, String)])
  func shouldNameThePage(_ title: String, _ answers: FormAnswers, _ expected: String) throws {
    let content = Self.content(title, [Self.line("on {{title}}")], form: [FormField(key: "client", label: "")])
    let made = try Self.made(content, answers)
    #expect(made.page.title == expected)
    if answers["title"] == nil { #expect(Self.outline(made.blocks) == ["on " + expected]) }
  }

  @Test func shouldPointLinksIntoTheCopy() throws {
    let content = Self.content("Root", [])
    let (root, child, outside, target) = (content.template.root, PageID(UUID.v7()), PageID(UUID.v7()), BlockID.new())
    var link = BlockAttributes()
    link.page = child
    let text = RichText([
      InlineSpan("child", InlineStyle(target: .page(child))), InlineSpan("block", InlineStyle(target: .block(root, target))),
      InlineSpan("other", InlineStyle(target: .page(outside))),
    ])
    var bundle = content.bundle
    bundle.pages[root]?.blocks = BlockTree(root, [BlockBranch(Block(id: target, .paragraph, text)), BlockBranch(Block(.pageLink, attributes: link))])
    bundle.pages[child] = PageContent(PageRecord(id: child, createdAt: 1, title: "Child of {{title}}", place: PagePlace(.page(root), rank: .first)))
    let made = TemplateEngine.instantiate(TemplateContent(content.template, bundle: bundle), in: .sample) { _ in UUID.v7() }
    let page = try #require(made.roots.first.flatMap { made.pages[$0] })
    let subpage = try #require(made.pages(in: .page(page.page.id)).first)
    let blocks = page.blocks.roots.compactMap { page.blocks[$0] }
    #expect(subpage.page.title == "Child of Root" && subpage.page.id != child)
    #expect(blocks.first?.text.targets == [.page(subpage.page.id), .block(page.page.id, try #require(blocks.first?.id)), .page(outside)])
    #expect(blocks.last?.attributes.page == subpage.page.id)
  }

  @Test func shouldLeaveTheTemplatesOfADatabaseAloneInsideATemplate() throws {
    let content = GalleryTemplate.habitTracker
    let template = TemplateGallery.content(of: content, on: .on("2026-01-01"))
    let made = TemplateEngine.instantiate(template, in: .sample) { _ in UUID.v7() }
    let database = try #require(made.roots.first.flatMap { made.pages[$0] })
    let row = try #require(made.rows(of: database.page.id).first)
    #expect(row.page.title == "Monday, March 9")
    #expect(row.cells.values.contains(.date(DateValue(.on("2026-03-09")))))
    let nested = try #require(made.templates.first)
    #expect(nested.database == database.page.id && database.page.layout.defaultTemplate == nested.id)
    #expect(made.pages[nested.root]?.page.title == "{{today|EEEE, MMMM d}}")
    #expect(made.pages[nested.root]?.cells.values.contains(.text("{{today}}")) == true)
  }

  @Test func shouldFindWhatATemplateAsksFor() {
    var link = BlockAttributes()
    link.url = "https://example.com/{{slug}}"
    let content = Self.content(
      "{{title}} {{client}}",
      [
        Self.line("{{Client}} {{nobody}} {{today|shout}} {{client:+1d}} {{price|upper}}"), BlockBranch(Block(.bookmark, attributes: link)),
        Self.section(TemplateCondition(key: "kind", .isAnswered), Self.line("{{today:+1d|yyyy}}")), Self.section(TemplateCondition(key: "gone", .isAnswered)), Self.section(nil),
      ],
      form: [
        FormField(key: "client", label: ""), FormField(key: "kind", label: ""), FormField(key: "price", label: "", type: .number), FormField(key: "spare", label: ""),
        FormField(key: "seed", label: ""), FormField(key: "note", label: "", defaultText: "{{seed}}"),
      ])
    let inspection = TemplateInspector.inspect(content)
    #expect(inspection.variables == ["title", "client", "nobody", "today", "price", "slug"])
    #expect(inspection.withoutQuestion == ["nobody", "slug"])
    #expect(inspection.unreadable == ["{{today|shout}}", "{{client:+1d}}"])
    #expect(inspection.unusedQuestions == ["spare", "note"])
    #expect(inspection.unknownConditions == ["gone"])
    #expect(inspection.sectionsWithoutCondition.count == 1 && !inspection.isClean)
  }
}
