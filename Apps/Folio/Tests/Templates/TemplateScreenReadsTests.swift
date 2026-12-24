import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("What the template screens read", TestTimeLimit.quick)
struct TemplateScreenReadsTests {
  @Test func shouldGroupTemplatesByWhereTheyAreOffered() async throws {
    let workspace = try TemplateBench.workspace()
    let writes = TemplateWrites(workspace)
    let database = try await PageWrites(workspace).createDatabase(DatabaseDraft(title: "Bugs")).page
    let bug = try await writes.create(.page, named: "Bug", for: database)
    try await writes.setDefault(bug.id, forRowsOf: database)
    let review = try await writes.create(.page, named: "Review")
    try await writes.setRecurrence(RecurrenceRule(.weekly, start: TemplateBench.monday), of: review.id)
    let old = try await writes.create(.block, named: "Old")
    try await writes.delete(old.id)
    let library = try await workspace.read { reads in try TemplatesModel.Library.load(on: TemplateBench.monday, in: reads) }
    #expect(library.templates.map(\.name) == ["Review"])
    #expect(library.rows.map(\.database.title) == ["Bugs"])
    #expect(library.rows.first?.templates.map(\.name) == ["Bug"] && library.rows.first?.usual == bug.id)
    #expect(library.repeating.map(\.id) == [review.id])
    #expect(library.deletedCount == 1 && !library.isEmpty)
  }

  @Test func shouldShowATemplateWithItsSectionsAndItsPlace() async throws {
    let workspace = try TemplateBench.workspace()
    let writes = TemplateWrites(workspace)
    let folder = try await PageWrites(workspace).createFolder(titled: "Journal")
    let template = try await writes.create(.page, named: "Day")
    try await writes.setDestination(folder, of: template.id)
    try await writes.setRecurrence(RecurrenceRule(.daily, start: TemplateBench.monday), of: template.id)
    let section = try await TemplateBlocks(workspace).addSection(TemplateCondition(key: "mood", .isAnswered), to: template.root)
    let shown = try #require(try await Self.shown(template.id, workspace))
    #expect(shown.destination?.id == folder && shown.database == nil && !shown.isUsual)
    #expect(shown.sections.map(\.id) == [section] && shown.sections.first?.page == template.root)
    #expect(shown.detail.inspection.unknownConditions == ["mood"])
    #expect(shown.repeating?.next == TemplateBench.monday.adding(days: 1))
  }

  @Test func shouldChangeAndRemoveASection() async throws {
    let workspace = try TemplateBench.workspace()
    let template = try await TemplateWrites(workspace).create(.page, named: "Day")
    let blocks = TemplateBlocks(workspace)
    let section = try await blocks.addSection(nil, to: template.root)
    try await blocks.setCondition(TemplateCondition(key: "weekday", .equals, "Friday"), of: section, on: template.root)
    #expect(try await Self.shown(template.id, workspace)?.sections.first?.condition == TemplateCondition(key: "weekday", .equals, "Friday"))
    try await blocks.remove([section], from: template.root)
    let shown = try #require(try await Self.shown(template.id, workspace))
    #expect(shown.sections.isEmpty)
  }

  @Test func shouldSayWhetherAGoneTemplateCanComeBack() async throws {
    let workspace = try TemplateBench.workspace()
    let writes = TemplateWrites(workspace)
    let template = try await writes.create(.page, named: "Day")
    try await writes.delete(template.id)
    let standing = try await workspace.read { reads in try TemplateModel.Standing.load(template.id, on: TemplateBench.monday, in: reads) }
    #expect(standing == .gone(canRestore: true))
    try await writes.deleteForever(template.id)
    let gone = try await workspace.read { reads in try TemplateModel.Standing.load(template.id, on: TemplateBench.monday, in: reads) }
    #expect(gone == .gone(canRestore: false))
  }

  private static func shown(_ template: TemplateID, _ workspace: FolioWorkspace) async throws -> TemplateModel.Shown? {
    let standing = try await workspace.read { reads in try TemplateModel.Standing.load(template, on: TemplateBench.monday, in: reads) }
    return if case .shown(let shown) = standing { shown } else { nil }
  }
}
