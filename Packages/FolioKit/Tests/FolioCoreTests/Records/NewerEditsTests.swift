import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import Testing

@testable import FolioCore

/// What an edit says of, keeps of and deliberately puts in the place of what a newer build wrote.
@Suite("Edits beside a newer version’s", TestTimeLimit.standard)
struct NewerEditsTests {
  private static func write(_ fields: [String: JSONValue], to ref: EntityRef, on desk: TestDesk) async throws {
    try await desk.workspace.store.write { transaction in _ = try transaction.set(ref, fields) }
  }

  private static func field(_ name: String, of ref: EntityRef, on desk: TestDesk) async throws -> JSONValue? {
    try await desk.workspace.store.read { transaction in
      guard case .record(let record)? = try transaction.state(of: ref, scope: .vault) else { return nil }
      return record.fields[ExactString(name)]?.value
    }
  }

  @Test func shouldNameEachOptionOfAViewItCannotRead() throws {
    let options = try #require(ViewOptions(stored: ["card_size": "giant", "preview": ["film": 1], "scale": "decade", "icon": ["hologram": 1], "calculations": ["title": "guess"]]))
    #expect(options.hasUnknownCardSize && options.hasUnknownPreview && options.hasUnknownTimelineScale && options.hasUnknownIcon)
    #expect(options.hasUnknownCalculation(of: .title) && !options.hasUnknownCalculation(of: .created))
    let known = try #require(ViewOptions(stored: ["card_size": "large", "preview": "none", "scale": nil, "calculations": ["title": "count_all"]]))
    #expect(!known.hasUnknownCardSize && !known.hasUnknownPreview && !known.hasUnknownTimelineScale && !known.hasUnknownIcon && !known.hasUnknownCalculation(of: .title))
  }

  @Test func shouldPutWhatAnOptionReadsAsInItsPlaceWhenTheOwnerChoosesIt() throws {
    var options = try #require(ViewOptions(stored: ["card_size": "giant", "preview": ["film": 1], "scale": "decade", "icon": ["hologram": 1], "later": 1]))
    (options.cardSize, options.preview, options.timelineScale, options.icon) = (.medium, .cover, .month, nil)
    #expect(options.stored == ["preview": "cover", "later": 1])
  }

  @Test func shouldTakeAnUnknownCalculationOffAColumn() async throws {
    let tasks = try await TaskDatabase.make()
    let view = try await tasks.desk.databases.addView("Plan", .table, to: tasks.id)
    try await Self.write(["options": ["calculations": ["title": "guess", "created": "guess", "weather": "sum"]]], to: view.ref, on: tasks.desk)
    try await tasks.desk.databases.setCalculation(nil, of: .title, in: view)
    try await tasks.desk.databases.setCalculation(.countAll, of: .created, in: view)
    #expect(try await Self.field("options", of: view.ref, on: tasks.desk) == ["calculations": ["created": "count_all", "weather": "sum"]])
  }

  @Test func shouldLeaveOnlyWhatItCannotAskOfAFilter() throws {
    let strange: JSONValue = ["field": "weather", "is": "sounds_like"]
    let known = FilterCondition(.title, .isNotEmpty).stored
    let filter = try #require(FilterNode(stored: ["all": [known, strange, ["any": [known, strange]], ["any": [known]]]]))
    #expect(filter.unknownPart?.stored == ["all": [strange, ["any": [strange]]]])
    #expect(FilterNode(stored: ["all": [known]])?.unknownPart == nil && FilterNode(stored: known)?.unknownPart == nil)
    #expect(FilterNode(stored: strange)?.unknownPart?.stored == strange)
  }

  @Test func shouldSetASpanOfDaysOverOneItDoesNotKnow() throws {
    var rule = try #require(GroupingRule(stored: ["field": "created", "by": "season", "tint": 1]))
    #expect(rule.granularity == .month && rule.hasUnknownGranularity)
    rule.hidesEmpty = true
    rule.granularity = .month
    #expect(rule.stored == ["field": "created", "by": "season", "tint": 1, "hides_empty": true])
    rule.setGranularity(.month)
    #expect(rule.stored == ["field": "created", "by": "month", "tint": 1, "hides_empty": true] && !rule.hasUnknownGranularity)
    rule.hidden = ["month:2026-01-01"]
    #expect(rule.moved(to: .edited).stored == ["field": "edited", "by": "month", "tint": 1, "hides_empty": true])
  }

  @Test func shouldSetATypeAndAFrequencyOverOnesItDoesNotKnow() throws {
    var question = try #require(FormField(stored: ["key": "where", "label": "Where?", "type": "place", "near": "home"]))
    question.type = .text
    #expect(question.unknownType == "place")
    question.setType(.text)
    #expect(question.unknownType == nil && question.stored == ["key": "where", "label": "Where?", "type": "text", "near": "home"])

    var rule = try #require(RecurrenceRule(stored: ["frequency": "every_full_moon", "interval": 3, "start": "2026-03-01", "phase": "full"]))
    rule.interval = 2
    #expect(rule.unknownFrequency == "every_full_moon" && rule.next(after: rule.start) == nil)
    rule.setFrequency(.daily)
    #expect(rule.unknownFrequency == nil && rule.stored == ["frequency": "daily", "interval": 1, "start": "2026-03-01", "phase": "full"])
  }

  @Test func shouldNameWhatAPropertyAndABlockCannotSay() throws {
    let config = try #require(PropertyConfig(stored: ["number_style": "roman", "rollup_function": "guess"]))
    #expect(config.hasUnknownNumberStyle && config.hasUnknownRollupFunction && config.holdsUnknownRollup && config.numberStyle == .plain)
    #expect(!PropertyConfig().hasUnknownNumberStyle && !PropertyConfig().holdsUnknownRollup)
    #expect(PageLayout(stored: ["font": "comic"])?.hasUnknownFont == true && PageLayout(stored: ["font": "serif"])?.hasUnknownFont == false)
    var attributes = try #require(BlockAttributes(stored: ["color": "ultraviolet", "icon": ["hologram": 1], "align": "middle", "condition": ["key": "a", "is": "near"]]))
    #expect(attributes.hasUnknownColor && attributes.hasUnknownIcon && attributes.hasUnknownAlignment && attributes.holdsUnknownCondition)
    (attributes.color, attributes.icon, attributes.alignment, attributes.condition) = (nil, nil, .leading, nil)
    #expect(attributes.isEmpty)
  }

  @Test func shouldPutBackAnIconAndACoverItCannotRead() async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("Plan")
    let (icon, cover): (JSONValue, JSONValue) = (["hologram": 1], ["color": "red", "blur": 4])
    try await Self.write(["icon": icon, "cover": cover], to: page.ref, on: desk)
    let before = try #require(try await desk.stored(page))
    try await desk.pages.setIcon(nil, of: page)
    try await desk.pages.setCover(.color(.blue), of: page)
    #expect(try await desk.stored(page)?.hasUnknownIcon == false)
    try await desk.pages.setIcon(before.keptIcon, of: page)
    try await desk.pages.setCover(before.keptCover, of: page)
    #expect(try await Self.field("icon", of: page.ref, on: desk) == icon)
    #expect(try await Self.field("cover", of: page.ref, on: desk) == cover)
  }

  @Test func shouldMoveAPictureInsideACoverAndKeepTheRestOfIt() throws {
    let file = FileReference(blob: .random(), name: "a.png", type: "public.png", bytes: 1)
    let stored: JSONValue = ["file": file.stored, "offset": 500, "blur": 4]
    #expect(Kept<PageCover>(stored: stored).placed(at: 200).stored == ["file": file.stored, "offset": 200, "blur": 4])
    #expect(Kept<PageCover>(stored: ["film": 1]).placed(at: 200).stored == ["film": 1])
  }

  @Test func shouldNotGiveAnOptionAPartOfTheWorkOverOneItDoesNotKnow() async throws {
    let tasks = try await TaskDatabase.make()
    let desk = tasks.desk
    for priority in tasks.priorities { try await Self.write(["group": "waiting"], to: priority.ref, on: desk) }
    try await Self.write(["color": "ultraviolet", "name": "Doing"], to: tasks.priorities[0].ref, on: desk)
    let option = try #require(try await desk.optionRecords(of: tasks.priority).first)
    #expect(option.hasUnknownGroup && option.hasUnknownColor)
    try await desk.databases.changeType(of: tasks.priority, to: .status, statuses: OptionDraft.statuses(todo: "To Do", active: "Doing", done: "Done"))
    #expect(try await Self.field("group", of: tasks.priorities[0].ref, on: desk) == "waiting")
    #expect(try await Self.field("color", of: tasks.priorities[0].ref, on: desk) == "ultraviolet")
    // Options of a part it cannot read stand for none, so the one for what is to do is still made.
    #expect(try await desk.optionRecords(of: tasks.priority).contains { $0.name == "To Do" && $0.group == .todo })
  }

  @Test func shouldStartAndDropNoRowOnAnOptionOfAPartItDoesNotKnow() async throws {
    let tasks = try await TaskDatabase.make()
    let desk = tasks.desk
    try await Self.write(["group": "waiting"], to: tasks.statuses[0].ref, on: desk)
    let ready = try await desk.databases.addOption(OptionDraft("Ready", group: .todo), to: tasks.status)
    let row = try await tasks.add("Call the plumber", [tasks.status: .option(tasks.statuses[2])])
    let view = try await desk.databases.addView("Board", .board, to: tasks.id)
    try await desk.databases.setGrouping(GroupingRule(.property(tasks.status)), of: view)
    try await desk.databases.moveRows([row], from: .status(.done), to: .status(.todo), in: view)
    #expect(try await desk.cell(tasks.status, in: row) == .option(ready))
    let new = try await desk.databases.addRow(to: tasks.id, title: "New")
    #expect(try await desk.cell(tasks.status, in: new) == .option(ready))
  }

  @Test func shouldPasteAndClearAroundAValueItCannotRead() async throws {
    let tasks = try await TaskDatabase.make()
    let desk = tasks.desk
    let rows = [try await tasks.add("A", [tasks.points: .number(1)]), try await tasks.add("B", [tasks.points: .number(2)])]
    let held = FolioKey.cell(row: rows[0], tasks.points).ref
    try await Self.write(["value": ["orbit": 7]], to: held, on: desk)
    let target = GridTarget(tasks.id, rows: rows, fields: [.property(tasks.points)])
    let pasted = try await desk.databases.paste([["8"], ["9"]], into: target, locale: Locale(identifier: "en_US_POSIX"))
    #expect(pasted.kept == [GridPaste.Position(row: 0, column: 0)] && pasted.skipped.isEmpty)
    #expect(try await desk.cell(tasks.points, in: rows[1]) == .number(9))
    let cleared = try await desk.databases.fill(target, locale: Locale(identifier: "en_US_POSIX"))
    #expect(cleared.kept.count == 1 && cleared.skipped.isEmpty)
    #expect(try await desk.cell(tasks.points, in: rows[1]) == nil)
    #expect(try await Self.field("value", of: held, on: desk) == ["orbit": 7])
  }
}
