import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import FolioCore

/// What pages, blocks and templates of a newer build show here, and what copies, versions and edits of them keep.
@Suite("Pages and templates of a newer version", TestTimeLimit.standard)
struct NewerContentTests {
  private static func write(_ fields: [String: JSONValue], to ref: EntityRef, on desk: TestDesk) async throws {
    try await desk.workspace.store.write { transaction in _ = try transaction.set(ref, fields) }
  }

  private static func field(_ name: String, of ref: EntityRef, on desk: TestDesk) async throws -> JSONValue? {
    try await desk.workspace.store.read { transaction in
      guard case .record(let record)? = try transaction.state(of: ref, scope: .vault) else { return nil }
      return record.fields[ExactString(name)]?.value
    }
  }

  private static func only<Element>(_ elements: [Element]) throws -> Element {
    #expect(elements.count == 1)
    return try #require(elements.first)
  }

  @Test func shouldShowAPageInAPlaceItDoesNotKnowAtTheTop() async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("Plan")
    let place: JSONValue = ["in": "calendar", "of": "work", "rank": Rank.first.stored, "since": 4]
    try await Self.write(["place": place, "icon": ["hologram": 1], "cover": ["film": "x"]], to: page.ref, on: desk)
    let found = try await Self.only(desk.pages())
    #expect(found.id == page && found.icon == nil && found.hasUnknownIcon && found.cover == nil && found.hasUnknownCover)
    try await desk.pages.rename(page, to: "Other")
    #expect(try await Self.field("place", of: page.ref, on: desk) == place)
    #expect(try await Self.field("icon", of: page.ref, on: desk) == ["hologram": 1])
    // The owner sees none and says there is to be none.
    try await desk.pages.setIcon(nil, of: page)
    try await desk.pages.setCover(.color(.red), of: page)
    #expect(try await desk.stored(page)?.hasUnknownIcon == false)
    #expect(try await Self.field("cover", of: page.ref, on: desk) == ["color": "red"])
    let settings = WorkspaceSettings(desk.workspace)
    try await desk.workspace.store.write { transaction in
      var record = SettingsRecord()
      record.keptIcon = Kept(stored: ["hologram": 1])
      try record.save(in: &transaction)
    }
    #expect(try await settings.update { ($0.name, $0.icon) = ("Home", nil) }.hasUnknownIcon)
    try await settings.setIcon(nil)
    #expect(try await settings.current() == SettingsRecord(name: "Home"))
    let folder = try await desk.addPage("Folder", variant: .folder)
    try await desk.pages.move([page], to: .page(folder))
    let moved = try #require(try await desk.stored(page)?.place)
    #expect(moved.container == .page(folder) && moved.stored["since"] == 4)
  }

  @Test func shouldKeepWhatItDoesNotKnowInADuplicateAndFollowItsIDs() async throws {
    let desk = try TestDesk()
    let database = try await desk.addPage("Tasks", variant: .database)
    let property = try await desk.databases.addProperty(PropertyDraft("Points", .number), to: database)
    let view = try await desk.databases.addView("All", .table, to: database)
    let row = try await desk.databases.addRow(to: database, title: "One")
    let line = Block(.paragraph, "Words")
    try await desk.edit(row) { $0.insert([BlockBranch(line)], at: BlockPosition(index: 0)) }
    try await Self.write(["icon": ["page": row.stored], "layout": ["index": [row.stored]]], to: database.ref, on: desk)
    try await Self.write(["filter": ["near": [property.stored]], "sorts": [["field": property.stored, "then": [property.stored]]]], to: view.ref, on: desk)
    try await Self.write(["config": ["scale": ["of": property.stored]], "type": "gauge"], to: property.ref, on: desk)
    try await Self.write(["attributes": ["beside": line.id.stored], "text": ["text": [["t": "Words", "x": ["to": row.stored]]], "version": [:]]], to: line.id.ref, on: desk)
    try await desk.workspace.store.write { transaction in
      _ = try transaction.set(FolioKey.cell(row: row, property).ref, ["natural_key": FolioKey.cell(row: row, property).stored, "value": ["gauge": ["row": row.stored]]])
    }

    let copy = try await desk.pages.duplicate(database, suffix: "copy")
    let bundle = try await desk.workspace.read { try $0.bundle(of: [copy]) }
    let content = try #require(bundle.pages[copy])
    let newRow = try Self.only(bundle.rows(of: copy))
    let newProperty = try Self.only(content.database?.properties ?? [])
    let newView = try #require(content.database?.views.first { $0.name == "All" })
    #expect(content.page.keptIcon.stored == ["page": newRow.page.id.stored] && content.page.layout.members["index"] == [newRow.page.id.stored])
    #expect(newProperty.type == .unknown("gauge") && newProperty.config.members["scale"] == ["of": newProperty.id.stored])
    #expect(newView.filter?.stored == ["near": [newProperty.id.stored]])
    #expect(newView.sorts.stored == [["field": newProperty.id.stored, "then": [newProperty.id.stored]]])
    let block = try #require(newRow.blocks.ordered.first.flatMap { newRow.blocks[$0] })
    #expect(block.attributes.members["beside"] == block.id.stored && block.id != line.id)
    #expect(block.text.stored == [["t": "Words", "x": ["to": newRow.page.id.stored]]])
    #expect(newRow.cells[newProperty.id] == .unknown(["gauge": ["row": newRow.page.id.stored]]))
  }

  @Test func shouldBringBackWhatItDoesNotKnowFromAVersion() async throws {
    let desk = try TestDesk()
    let database = try await desk.addPage("Tasks", variant: .database)
    let view = try await desk.databases.addView("All", .table, to: database)
    let line = Block(.paragraph, "Words")
    try await desk.edit(database) { $0.insert([BlockBranch(line)], at: BlockPosition(index: 0)) }
    let fields: [(ref: EntityRef, name: String, value: JSONValue)] = [
      (database.ref, "icon", ["hologram": 1]), (database.ref, "cover", ["color": "red", "blur": 4]), (database.ref, "layout", ["font": "comic"]),
      (view.ref, "filter", ["all": [["field": "weather", "is": "near"]]]), (view.ref, "columns", [["field": "title", "shade": "dark"]]),
      (line.id.ref, "attributes", ["color": "ultraviolet"]),
    ]
    for (ref, name, value) in fields { try await Self.write([name: value], to: ref, on: desk) }
    let version = try #require(try await VersionWrites(desk.workspace).snapshotIfNeeded(database))
    try await desk.pages.setIcon(.emoji("x"), of: database)
    try await desk.pages.setCover(nil, of: database)
    try await desk.pages.setLayout(of: database) { $0.font = .mono }
    try await desk.databases.setFilter(nil, of: view)
    try await desk.databases.setWidth(200, of: .title, in: view)
    try await desk.edit(database) { tree in tree.update(line.id) { $0.attributes.color = .red } }
    let now = try #require(try await desk.workspace.read { try PageSnapshot.load(database, in: $0) })
    desk.advance(by: 5)
    _ = try await VersionWrites(desk.workspace).restore(version)
    for (ref, name, value) in fields { #expect(try await Self.field(name, of: ref, on: desk) == value, "\(name)") }
    let restored = try #require(try await desk.workspace.read { try PageSnapshot.load(database, in: $0) })
    let difference = SnapshotDiff(from: now, to: restored)
    #expect(difference.fields == [.icon, .cover, .layout] && difference.definitions.count == 1)
    #expect(try PageSnapshot(stored: restored.stored, of: .new(), page: database) == restored)
  }

  @Test func shouldTypeBesideWordsWithAMarkItDoesNotKnow() throws {
    let stored: JSONValue = ["Say ", ["t": "loud", "m": "bw", "voice": "deep"], " words"]
    let block = Block(id: .new(), .paragraph, try #require(RichText(stored: stored)))
    var editor = EditorState(BlockTree(.new(), [BlockBranch(block)]))
    func text() -> JSONValue? { editor.tree[block.id]?.text.stored }
    #expect(text() == stored && editor.tree[block.id]?.text.plain == "Say loud words")
    // Inside the words typing takes what is said of them; at their end it takes the marks alone.
    editor.select(.caret(block.id, 6))
    editor.type("OO", at: Date(timeIntervalSince1970: 1))
    #expect(text() == ["Say ", ["t": "loOOud", "m": "bw", "voice": "deep"], " words"])
    editor.select(.caret(block.id, 10))
    editor.type("er", at: Date(timeIntervalSince1970: 9))
    #expect(text() == ["Say ", ["t": "loOOud", "m": "bw", "voice": "deep"], ["t": "er", "m": "bw"], " words"])
    editor.select(.text(TextSelection(.text(block.id), 0..<12)))
    editor.toggle(.italic)
    #expect(text() == [["t": "Say ", "m": "i"], ["t": "loOOud", "m": "biw", "voice": "deep"], ["t": "er", "m": "biw"], " words"])
    editor.clearFormatting()
    #expect(text() == ["Say ", ["t": "loOOud", "voice": "deep"], "er words"] && !editor.canClearFormatting)
    editor.undo()
    editor.undo()
    editor.undo()
    editor.undo()
    #expect(text() == stored)
  }

  @Test func shouldKeepACellItCannotReadThroughTableEdits() async throws {
    let desk = try TestDesk()
    let branches = Sketch.branches("table a b\n  row a=one b=two")
    let row = try #require(branches.first?.children.first?.block.id)
    let table = try #require(branches.first?.block.id)
    let page = try await desk.addPage("Plan", branches)
    let columns: JSONValue = [["id": "a", "align": "end"], ["id": "b"]]
    try await Self.write(["attributes": ["cells": ["a": ["chart": 1], "b": ["two"]]]], to: row.ref, on: desk)
    try await Self.write(["attributes": ["columns": columns, "striped": true]], to: table.ref, on: desk)
    var editor = EditorState(try await desk.blocks(of: page))
    let base = editor.tree
    editor.setWidth(120, ofColumn: "a", of: table)
    editor.setText("three", of: .cell(row, column: "b"), selection: 5..<5, at: desk.now)
    let edited = editor.tree
    try await desk.workspace.write { moment, transaction in _ = try BlockWrites.commit(edited, from: base, at: moment, in: &transaction) }
    #expect(try await Self.field("attributes", of: table.ref, on: desk) == ["columns": [["id": "a", "align": "end", "width": 120], ["id": "b"]], "striped": true])
    let cells = try #require(try await Self.field("attributes", of: row.ref, on: desk)?["cells"])
    #expect(cells == ["a": ["chart": 1], "b": ["three"]])
  }

  @Test func shouldUseATemplateWithoutThePartsItDoesNotKnow() async throws {
    let desk = try TestDesk()
    let section = Block(.conditional)
    let template = try await desk.addTemplate("Trip", title: "{{where}}", [BlockBranch(section, [BlockBranch(Block(.paragraph, "Pack {{what}}"))])])
    let place: JSONValue = ["key": "where", "label": "Where?", "type": "place", "near": "home"]
    let form: JSONValue = [place, ["key": "what", "label": "What?", "type": "text"], ["key": "who", "label": "Who?", "type": "text"]]
    let rule: JSONValue = ["frequency": "every_full_moon", "interval": 1, "start": "2026-03-01", "phase": "full"]
    let condition: JSONValue = ["key": "where", "is": "near", "value": "home"]
    try await Self.write(["form": form, "recurrence": rule], to: template.id.ref, on: desk)
    try await Self.write(["attributes": ["condition": condition]], to: section.id.ref, on: desk)

    let content = try await desk.workspace.read { try TemplateContent.load(template.id, in: $0) }
    #expect(content.template.form.map(\.unknownType) == ["place", nil, nil] && content.template.form[0].type == .text)
    #expect(TemplateForm.problems(in: content.template.form).isEmpty)
    let inspection = TemplateInspector.inspect(content)
    #expect(inspection.sectionsWithUnknownCondition == [section.id] && inspection.sectionsWithoutCondition.isEmpty && inspection.isClean)
    #expect(inspection.unusedQuestions.isEmpty, "the condition it cannot read may ask who")
    let made = try await desk.runner.create(template.id, answers: ["where": .text("Rome"), "what": .text("socks")])
    #expect(try await desk.stored(made)?.title == "Rome")
    #expect(try await desk.texts(of: made).contains("Pack socks"))

    // Nothing is made by a rule it cannot follow, and the rule stays whatever is changed beside it.
    #expect(try await desk.recurring.run() == RecurringTemplates.Outcome())
    let today = desk.workspace.moment().today
    let item = try #require(try await desk.workspace.read { try RecurringPages.load(on: today, in: $0) }.items.first)
    #expect(item.day == nil && item.next == nil)
    try await desk.templates.rename(template.id, to: "Journey")
    var paused = try #require(content.template.recurrence)
    paused.isPaused = true
    try await desk.templates.setRecurrence(paused, of: template.id)
    #expect(try await Self.field("recurrence", of: template.id.ref, on: desk) == rule.setting(["paused"], to: true))
    var questions = content.template.form
    questions[0].label = "Where to?"
    try await desk.templates.setForm(questions, of: template.id)
    #expect(try await Self.field("form", of: template.id.ref, on: desk) == form.setting(["0", "label"], to: "Where to?"))
    let copy = try await desk.templates.duplicate(template.id, named: "Copy")
    #expect(copy.form.stored == form.setting(["0", "label"], to: "Where to?") && copy.recurrence?.stored == rule.setting(["paused"], to: true))
    questions[0].type = .choice
    questions[0].choices = ["Rome"]
    try await desk.templates.setForm(questions, of: template.id)
    #expect(try await desk.workspace.read { try $0.template(template.id) }?.form[0].unknownType == nil)
  }

  @Test func shouldTakeWhatItDoesNotKnowIntoACopyOfABackup() async throws {
    let desk = try TestDesk()
    let tag = try await TagWrites(desk.workspace).create("work", color: .red)
    let database = try await desk.newDatabase()
    let view = try await desk.databases.addView("All", .table, to: database)
    try await Self.write(["color": "ultraviolet"], to: tag.ref, on: desk)
    try await Self.write(["filter": ["not": ["tags": [tag.stored]]]], to: view.ref, on: desk)
    let folder = try ArchiveFolder()
    let url = try await BackupExporter(desk.workspace, appVersion: "1").export(to: folder.file("a.foliobackup"), source: nil).url
    let other = try TestDesk(seed: 2)
    let copied = try await BackupRestorer(other.workspace).restoreAsCopy(from: url, folder: "Copy")
    let made = try await Self.only(other.workspace.read { try $0.tags() })
    #expect(made.keptColor.stored == "ultraviolet" && made.name == "work")
    let bundle = try await other.workspace.read { try $0.bundle(of: copied.roots) }
    let filters = bundle.pages.values.flatMap { $0.database?.views ?? [] }.compactMap(\.filter)
    #expect(filters.map(\.stored) == [["not": ["tags": [made.id.stored]]]])
  }
}
