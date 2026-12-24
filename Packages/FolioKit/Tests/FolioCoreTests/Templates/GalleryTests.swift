import Foundation
import ShadowCore
import Testing

@testable import FolioCore

@Suite("TemplateGallery", TestTimeLimit.standard)
struct TemplateGalleryTests {
  @Test(arguments: GalleryTemplate.allCases)
  func shouldAskForEverythingItUses(_ template: GalleryTemplate) {
    let content = TemplateGallery.content(of: template, on: .on("2026-03-09"))
    let inspection = TemplateInspector.inspect(content)
    #expect(inspection.isClean, "\(inspection)")
    #expect(TemplateForm.problems(in: content.template.form).isEmpty)
    #expect(!template.name.isEmpty && !template.summary.isEmpty && content.template.name == template.name && content.template.variant.known == template.variant)
  }

  @Test(arguments: GalleryTemplate.allCases)
  func shouldMakeAPageWithoutAnyVariableLeft(_ template: GalleryTemplate) async throws {
    let desk = try TestDesk()
    let record = try await TemplateGallery.add(template, to: desk.workspace)
    #expect(try await desk.workspace.read { try TemplateList.load(in: $0) }.templates.map(\.id) == [record.id])
    var answers = FormAnswers()
    for field in record.form where field.isRequired && field.defaultText.isEmpty {
      answers[field.key] = field.type == .date ? .date(DateValue(.on("2026-05-01"))) : .text("Lisbon")
    }
    let made = try await desk.runner.create(record.id, answers: answers)
    let bundle = try await desk.workspace.read { try $0.bundle(of: [made]) }
    for content in bundle.pages.values {
      #expect(!content.page.title.isEmpty && !content.page.title.contains("{{"))
      for id in content.blocks.ordered {
        guard let block = content.blocks[id] else { continue }
        #expect(block.type != .conditional && !block.text.plain.contains("{{") && !block.attributes.cells.values.contains { $0.plain.contains("{{") })
        if block.type == .databaseView { #expect(block.attributes.page.flatMap { bundle.pages[$0]?.database?.views.contains { $0.id == block.attributes.view } } == true) }
      }
      guard case .database(let database) = content.page.place.container else { continue }
      let properties = Dictionary(uniqueKeysWithValues: (bundle.pages[database]?.database?.properties ?? []).map { ($0.id, $0) })
      for (property, value) in content.cells {
        #expect(properties[property] != nil)
        if properties[property]?.type.known == .date { #expect({ if case .date = value { true } else { false } }(), "\(value)") }
      }
    }
  }

  @Test func shouldLookAsItsNameSays() async throws {
    let desk = try TestDesk()
    let meeting = try await TemplateGallery.add(.meetingNotes, to: desk.workspace)
    let answers: FormAnswers = ["title": .text("Kickoff"), "attendees": .text("Ada, Grace"), "kind": .text("Client")]
    let made = try await desk.runner.create(meeting.id, answers: answers)
    #expect(try await desk.page(made)?.title == "Kickoff")
    let texts = try await desk.texts(of: made)
    #expect(texts.first == "When: March 9, 2026\nWho: Ada, Grace")
    #expect(texts.contains("What the client asked for") && !texts.contains("Check-in") && texts.contains("Send these notes to Ada, Grace"))

    let journal = try await TemplateGallery.add(.dailyJournal, to: desk.workspace)
    let folder = try #require(try await desk.pages().first { $0.title == "Journal" })
    #expect(journal.destination == folder.id && folder.variant == .folder)
    try await desk.recurring.run()
    #expect(try await desk.pages(in: .page(folder.id)).map(\.title) == ["Monday, March 9"])
  }

  @Test func shouldNameAWeekWithTheYearItBelongsTo() throws {
    let content = TemplateGallery.content(of: .weeklyReview, on: .on("2026-01-01"))
    var context = TemplateContext.sample
    context.day = .on("2027-01-01")
    let made = TemplateEngine.instantiate(content, in: context) { _ in UUID.v7() }
    #expect(made.roots.first.flatMap { made.pages[$0]?.page.title } == "Week 53, 2026")
  }

  @Test func shouldMakeASecondOneWhenItIsAddedAgain() async throws {
    let desk = try TestDesk()
    for _ in 0..<2 { try await TemplateGallery.add(.projectPlan, to: desk.workspace) }
    let list = try await desk.workspace.read { try TemplateList.load(in: $0) }
    #expect(list.templates.count == 2 && list.templates[0].root != list.templates[1].root)
    #expect(GalleryTemplate.allCases.count >= 8 && Set(GalleryTemplate.allCases.map(\.name)).count == GalleryTemplate.allCases.count)
  }
}

@Suite("StarterContent", TestTimeLimit.standard)
struct StarterContentTests {
  @Test func shouldFillANewWorkspaceOnce() async throws {
    let desk = try TestDesk()
    let welcome = try #require(try await StarterContent.add(to: desk.workspace))
    #expect(try await desk.pages().map(\.title) == ["Welcome to Your Workspace", "Tasks"])
    #expect(try await desk.pages(in: .page(welcome)).map(\.title) == ["Ideas"])
    let blocks = try await desk.blocks(of: welcome)
    let used = Set(blocks.ordered.compactMap { blocks[$0]?.type.known })
    #expect(used.isSuperset(of: [.heading2, .todo, .toggle, .callout, .columns, .table, .code, .quote, .pageLink, .databaseView, .divider]))
    let tasks = try #require(try await desk.pages().last)
    #expect(try await desk.workspace.read { try $0.views(of: tasks.id) }.map(\.layout.known) == [.table, .board, .calendar])
    #expect(try await desk.pages(in: .database(tasks.id)).count == 4)
    #expect(try await desk.workspace.read { try TemplateList.load(in: $0) }.templates.map(\.name) == ["Meeting Notes"])
    #expect(try await StarterContent.add(to: desk.workspace) == nil)
    for page in try await desk.pages() { try await desk.editPage(page.id) { $0.trashedAt = 1 } }
    #expect(try await StarterContent.add(to: desk.workspace) == nil, "the owner threw it away")
  }

  @Test func shouldLeaveAWorkspaceWithPagesAlone() async throws {
    let desk = try TestDesk()
    try await desk.addPage("Mine")
    #expect(try await StarterContent.add(to: desk.workspace) == nil)
    #expect(try await desk.pages().map(\.title) == ["Mine"])
  }

  @Test func shouldBeOneOnTwoDevicesThatBothStartedEmpty() async throws {
    let (desk, other) = (try TestDesk(), try TestDesk(seed: 2, start: TestDesk.start + 86_400 * 2))
    let welcome = try #require(try await StarterContent.add(to: desk.workspace))
    let line = try #require(try await desk.blocks(of: welcome).roots.first)
    try await desk.edit(welcome) { tree in
      tree.update(line) { block in
        block.text = "My own words"
        block.type = .known(.quote)
      }
    }
    let tasks = try #require(try await desk.pages().last)
    let (column, view, row) = try await desk.workspace.read { reads in
      (try reads.properties(of: tasks.id).first, try reads.views(of: tasks.id).first, try reads.pages(in: .database(tasks.id)).first)
    }
    let (changed, shown, moved) = (try #require(column), try #require(view), try #require(row))
    try await desk.workspace.write { _, transaction in
      try PageRecord.edit(tasks.id, in: &transaction) { page in
        page.title = "Work"
        page.place = PagePlace(.page(welcome), rank: .first)
      }
      try PropertyRecord.edit(changed.id, in: &transaction) { $0.name = "Job" }
      try ViewRecord.edit(shown.id, in: &transaction) { $0.name = "Mine" }
      try PageRecord.edit(moved.id, in: &transaction) { $0.title = "Real work" }
    }
    #expect(try await StarterContent.add(to: other.workspace) == welcome)
    try await desk.exchange(with: other)
    for device in [desk, other] {
      #expect(try await device.pages().map(\.id) == [welcome])
      let work = try #require(try await device.page(tasks.id))
      #expect(work.title == "Work" && work.place.container == .page(welcome))
      #expect(try await device.page(moved.id)?.title == "Real work")
      #expect(try await device.workspace.read { try $0.property(changed.id) }?.name == "Job")
      #expect(try await device.workspace.read { try $0.view(shown.id) }?.name == "Mine")
      #expect(try await device.blocks(of: welcome)[line]?.type == .known(.quote))
      #expect(try await device.blocks(of: welcome).roots.count == desk.blocks(of: welcome).roots.count)
      #expect(try await device.texts(of: welcome).first == "My own words")
      #expect(try await device.workspace.read { try TemplateList.load(in: $0) }.templates.count == 1)
      #expect(try await device.workspace.read { try $0.all(ConflictRecord.self) }.isEmpty)
    }
  }
}
