import Foundation
import GRDB
import ShadowCore
import ShadowStore
import Testing

@testable import FolioCore

@Suite("RecurringTemplates", TestTimeLimit.standard)
struct RecurringTemplatesTests {
  static let day = 86_400.0

  private static func journal(_ desk: TestDesk, _ rule: RecurrenceRule = RecurrenceRule(.daily, start: .on("2026-03-01"))) async throws -> TemplateRecord {
    let template = try await desk.addTemplate(
      "Journal", title: "{{today|EEEE d}}", [TemplateRunnerTests.line("{{today}}"), BlockBranch(Block(.todo, "Plan")), TemplateRunnerTests.line("")])
    _ = try await desk.addPage("Sub", in: .page(template.root))
    try await desk.templates.setRecurrence(rule, of: template.id)
    return template
  }

  private static func lostTexts(_ desk: TestDesk) async throws -> Int {
    try await desk.workspace.read { reads in
      let notes = try reads.run { database in try database.tableExists(LostTextTable.name) ? Int.fetchOne(database, sql: "SELECT count(*) FROM \(LostTextTable.name)") ?? 0 : 0 }
      return try notes + reads.all(ConflictRecord.self).count
    }
  }

  @Test func shouldMakeTheLastDayThatWasMissedAndOnlyOnce() async throws {
    let desk = try TestDesk()
    let template = try await Self.journal(desk, RecurrenceRule(.weekly, weekdays: [5], start: .on("2026-01-01")))
    let made = try await desk.recurring.run()
    #expect(made.failed.isEmpty && made.made.map(\.template) == [template.id] && made.made.first?.day == .on("2026-03-06"))
    let page = try #require(try await desk.pages().first)
    #expect(page.id == made.made.first?.page && page.title == "Friday 6")
    #expect(try await desk.texts(of: page.id) == ["March 6, 2026", "Plan", ""])
    #expect(try await desk.pages(in: .page(page.id)).map(\.title) == ["Sub"])
    #expect(try await desk.recurring.run() == RecurringTemplates.Outcome())
    desk.advance(by: 4 * Self.day)
    #expect(try await desk.recurring.run().made.map(\.day) == [.on("2026-03-13")])
    #expect(try await desk.pages().map(\.title) == ["Friday 6", "Friday 13"])
  }

  @Test func shouldNotMakeAPageAgainThatTheOwnerThrewAway() async throws {
    let desk = try TestDesk()
    _ = try await Self.journal(desk)
    let first = try #require(try await desk.recurring.run().made.first).page
    try await desk.editPage(first) { $0.trashedAt = 5 }
    #expect(try await desk.recurring.run().made.isEmpty)
    try await desk.purge(first)
    #expect(try await desk.recurring.run() == RecurringTemplates.Outcome())
    #expect(try await desk.pages().isEmpty)
  }

  @Test func shouldSayWhatWasMadeLastAndComesNext() async throws {
    let desk = try TestDesk()
    let template = try await Self.journal(desk, RecurrenceRule(.weekly, start: .on("2026-03-09")))
    _ = try await desk.addTemplate("Once")
    func item() async throws -> RecurringPages.Item? {
      let today = desk.workspace.moment().today
      let pages = try await desk.workspace.read { try RecurringPages.load(on: today, in: $0) }
      #expect(pages.items.map(\.id) == [template.id])
      return pages.items.first
    }
    let first = try await item()
    #expect(first?.day == .on("2026-03-09") && first?.page == nil && first?.next == .on("2026-03-16"))
    let made = try #require(try await desk.recurring.run().made.first).page
    desk.advance(by: 3 * Self.day)
    #expect(try await item()?.page?.id == made)
    var paused = RecurrenceRule(.weekly, start: .on("2026-03-09"))
    paused.isPaused = true
    try await desk.templates.setRecurrence(paused, of: template.id)
    let last = try await item()
    #expect(last?.page?.id == made && last?.next == nil)
    try await desk.editPage(made) { $0.trashedAt = 1 }
    #expect(try await item()?.page == nil)
  }

  @Test func shouldLeaveOutTemplatesThatDoNotRepeatNow() async throws {
    let desk = try TestDesk()
    var paused = RecurrenceRule(.daily, start: .on("2026-03-01"))
    paused.isPaused = true
    _ = try await Self.journal(desk, paused)
    _ = try await Self.journal(desk, RecurrenceRule(.daily, start: .on("2026-04-01")))
    let deleted = try await Self.journal(desk)
    try await desk.templates.delete(deleted.id)
    #expect(try await desk.recurring.run() == RecurringTemplates.Outcome())
  }

  @Test func shouldPutPagesWhereTheOwnerWantsThem() async throws {
    let desk = try TestDesk()
    let folder = try await desk.addPage("Journal", variant: .folder)
    let template = try await Self.journal(desk)
    try await desk.templates.setDestination(folder, of: template.id)
    try await desk.recurring.run()
    #expect(try await desk.pages(in: .page(folder)).map(\.title) == ["Monday 9"])
    try await desk.editPage(folder) { $0.trashedAt = 1 }
    desk.advance(by: Self.day)
    try await desk.recurring.run()
    #expect(try await desk.pages().filter { $0.trashedAt == nil }.map(\.title) == ["Tuesday 10"], "without its folder a page goes to the top")
    #expect(try await desk.workspace.read { try TemplateDetail.load(template.id, in: $0) }?.destination == nil)
  }

  @Test func shouldMakeRowsOfItsDatabase() async throws {
    let desk = try TestDesk()
    let habits = try await desk.runner.create(try await TemplateGallery.add(.habitTracker, to: desk.workspace).id)
    let row = try #require(try await desk.workspace.read { try RowTemplates.load(for: habits, in: $0) }.templates.first)
    try await desk.templates.setRecurrence(RecurrenceRule(.daily, start: .on("2026-03-09")), of: row.id)
    desk.advance(by: Self.day)
    let made = try #require(try await desk.recurring.run().made.first)
    #expect(try await desk.pages(in: .database(habits)).map(\.title) == ["Monday, March 9", "Tuesday, March 10"])
    #expect(try await desk.workspace.read { try $0.cells(of: made.page) }.values.map { $0 } == [.date(DateValue(.on("2026-03-10")))])
    try await desk.editPage(habits) { $0.trashedAt = 1 }
    desk.advance(by: Self.day)
    #expect(try await desk.recurring.run() == RecurringTemplates.Outcome(), "rows of a database in the trash belong nowhere else")
  }

  @Test func shouldGoOnWhenOneTemplateFails() async throws {
    let desk = try TestDesk()
    let broken = TemplateRecord(
      id: TemplateID(UUID.v7()), variant: .page, root: PageID(UUID.v7()), name: "Early", recurrence: RecurrenceRule(.daily, start: .on("2026-03-01")), rank: .first)
    let asks = TemplateRecord(id: TemplateID(UUID.v7()), variant: .page, root: broken.root, name: "B", rank: .first)
    try await desk.workspace.write { _, transaction in
      try broken.create(in: &transaction)
      try asks.create(in: &transaction)
    }
    let template = try await Self.journal(desk)
    let outcome = try await desk.recurring.run()
    #expect(outcome.made.map(\.template) == [template.id])
    #expect(outcome.failed.map(\.template) == [broken.id] && outcome.failed.first?.error.reason == .templateContentAbsent)
  }

  @Test func shouldMakeOnePageOnTwoDevicesThatAreApart() async throws {
    let (desk, other) = (try TestDesk(), try TestDesk(seed: 2))
    let template = try await Self.journal(desk)
    try await desk.send(to: other)
    let first = try #require(try await desk.recurring.run().made.first).page
    other.advance(by: 3_600)
    #expect(try await other.recurring.run().made.map(\.page) == [first])
    try await desk.exchange(with: other)
    for device in [desk, other] {
      #expect(try await device.pages().map(\.id) == [first])
      #expect(try await device.texts(of: first) == ["March 9, 2026", "Plan", ""])
      #expect(try await device.pages(in: .page(first)).count == 1)
      #expect(try await Self.lostTexts(device) == 0)
      #expect(try await device.recurring.run() == RecurringTemplates.Outcome())
    }
    let templates = [try await desk.workspace.read { try $0.template(template.id) }, try await other.workspace.read { try $0.template(template.id) }]
    #expect(templates[0] != nil && templates[0] == templates[1])
  }

  @Test(arguments: [false, true])
  func shouldKeepWhatTheOwnerWroteBeforeTheOtherDeviceMadeThePage(_ isKeptAsConflict: Bool) async throws {
    let (desk, other) = (try TestDesk(), try TestDesk(seed: 2))
    _ = try await Self.journal(desk)
    try await desk.send(to: other)
    let page = try #require(try await desk.recurring.run().made.first).page
    let tree = try await desk.blocks(of: page)
    let (dateLine, todo, last) = (tree.roots[0], tree.roots[1], tree.roots[2])
    try await desk.edit(page) { tree in
      tree.update(last) { $0.text = "Slept well" }
      tree.update(todo) { block in
        block.isChecked = true
        block.attributes.color = .red
      }
      tree.remove(dateLine)
      tree.insert([TemplateRunnerTests.line("A line of my own")], at: BlockPosition(index: 2))
    }
    // The other device was away and makes the page hours after it was written in.
    other.advance(by: 6 * 3_600)
    try await other.recurring.run()
    try await desk.exchange(with: other)
    #expect(try await Self.lostTexts(desk) == 1)
    if isKeptAsConflict { try await Self.keepLostTexts(desk) }
    try await desk.send(to: other)
    try await (isKeptAsConflict ? other : desk).recurring.run()
    try await desk.exchange(with: other)
    for device in [desk, other] {
      let merged = try await device.blocks(of: page)
      #expect(merged.ordered.compactMap { merged[$0]?.text.plain } == ["Plan", "Slept well", "A line of my own"])
      #expect(merged[todo]?.isChecked == true && merged[todo]?.attributes.color == .red)
      #expect(try await Self.lostTexts(device) == 0)
    }
  }

  /// Turns the notes of a sync into conflict records, as the history does.
  private static func keepLostTexts(_ desk: TestDesk) async throws {
    try await desk.workspace.write { moment, transaction in
      for row in try IndexReads(transaction).run({ database in try Row.fetchAll(database, sql: "SELECT * FROM \(LostTextTable.name)") }) {
        let text = try CanonicalJSON.decode(Data((row["text"] as String).utf8), mode: .lenient)
        guard let id = ConflictID(row["id"] as String), let page = PageID(row["page"] as String), let block = BlockID(row["block"] as String), let lost = RichText(stored: text)
        else {
          continue
        }
        try ConflictRecord(id: id, page: page, block: block, text: lost, keptAt: moment.millis).create(in: &transaction)
      }
      do { try transaction.database.execute(sql: "DELETE FROM \(LostTextTable.name)") } catch { throw FolioError(.invalidRecord, "\(error)") }
    }
  }

  @Test func shouldLeaveARealConflictAlone() async throws {
    let (desk, other) = (try TestDesk(), try TestDesk(seed: 2))
    _ = try await Self.journal(desk)
    let page = try #require(try await desk.recurring.run().made.first).page
    try await desk.send(to: other)
    let block = try #require(try await desk.blocks(of: page).roots.last)
    try await desk.edit(page) { $0.update(block) { $0.text = "mine" } }
    other.advance(by: 60)
    try await other.edit(page) { $0.update(block) { $0.text = "yours" } }
    try await desk.exchange(with: other)
    #expect(try await Self.lostTexts(desk) == 1)
    try await desk.recurring.run()
    #expect(try await Self.lostTexts(desk) == 1)
    #expect(try await desk.texts(of: page).last == "yours")
  }
}
