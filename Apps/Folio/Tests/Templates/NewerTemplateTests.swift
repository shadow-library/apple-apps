import FolioCore
import Foundation
import ShadowCore
import Testing

@testable import Folio

/// A template that a newer version made, changed here in its setup.
@MainActor
@Suite("A template of a newer version", TestTimeLimit.standard)
struct NewerTemplateTests {
  private static let question: JSONValue = [
    "key": "where", "label": "Where?", "type": "place", "required": true, "choices": ["Home", "Office"], "default": "{{here}}", "near": "home",
  ]
  private static let rule: JSONValue = ["frequency": "every_full_moon", "interval": 3, "start": "2026-03-01", "phase": "full"]

  private let workspace: FolioWorkspace
  private let future: Future
  private let model: TemplateModel
  private let template: TemplateRecord

  init() async throws {
    workspace = try TemplateBench.workspace()
    future = Future(workspace)
    template = try await TemplateWrites(workspace).create(.page, named: "Visit")
    model = TemplateModel(id: template.id, services: LibraryServices.make(workspace, defaults: try LibraryBench.defaults()), window: FolioWindowModel())
  }

  private func stored() async throws -> TemplateRecord {
    let id = template.id
    let record = try await workspace.read { reads in try reads.template(id) }
    return try #require(record)
  }

  @Test func shouldEditAQuestionWhoseKindOfAnswerItDoesNotKnow() async throws {
    try await future.write(["form": [Self.question]], to: template.ref)
    let field = try #require(try await stored().form.first)
    var draft = QuestionDraft(field)
    #expect(draft.isNewer && draft.field == field, "saved as it was opened, nothing changes")
    draft.label = "Where is it?"
    draft.help = "A town"
    model.setForm([draft.field])
    try await LibraryBench.until { try await stored().form.first?.help == "A town" }
    guard case .object(var expected) = Self.question else { return }
    expected["label"] = "Where is it?"
    expected["help"] = "A town"
    #expect(try await future.field("form", of: template.ref) == [.object(expected)])

    // Text is what it shows, and can be chosen all the same.
    draft = QuestionDraft(try await stored().form.first)
    draft.type = .text
    #expect(!draft.isNewer)
    model.setForm([draft.field])
    try await LibraryBench.until { try await stored().form.first?.unknownType == nil }
    expected["type"] = "text"
    expected["choices"] = nil
    #expect(try await future.field("form", of: template.ref) == [.object(expected)])
  }

  @Test func shouldKeepARepetitionItDoesNotKnowUntilAnotherIsChosen() async throws {
    try await future.write(["recurrence": Self.rule], to: template.ref)
    let present = try await stored()
    #expect(TemplateWords.repeats(try #require(present.recurrence)) == String(localized: NewerVersion.name))
    #expect(RepeatingWords.next(nil, rule: present.recurrence, today: TemplateBench.monday) == String(localized: NewerVersion.name), "it has not ended")
    var paused = try #require(present.recurrence)
    paused.isPaused = true
    model.setRecurrence(paused)
    try await LibraryBench.until { try await stored().recurrence?.isPaused == true }
    guard case .object(var expected) = Self.rule else { return }
    expected["paused"] = true
    #expect(try await future.field("recurrence", of: template.ref) == .object(expected))

    model.setFrequency(.daily, of: try await stored())
    try await LibraryBench.until { try await stored().recurrence?.unknownFrequency == nil }
    expected["frequency"] = "daily"
    expected["interval"] = 1
    #expect(try await future.field("recurrence", of: template.ref) == .object(expected))
    model.setFrequency(nil, of: try await stored())
    try await LibraryBench.until { try await future.field("recurrence", of: template.ref) == nil }
  }

  @Test func shouldReplaceAConditionOnlyByOneThatIsChosen() async throws {
    let section = try await TemplateBlocks(workspace).addSection(nil, to: template.root)
    let condition: JSONValue = ["key": "where", "is": "near", "distance": 5]
    try await future.write(["attributes": ["condition": condition]], to: section.ref)
    let standing = try await workspace.read { [id = template.id] in try TemplateModel.Standing.load(id, on: TemplateBench.monday, in: $0) }
    guard case .shown(let shown) = standing, let held = shown.sections.first else {
      Issue.record("The template shows no section.")
      return
    }
    #expect(held.isUnreadable && held.condition == nil && shown.detail.inspection.sectionsWithUnknownCondition == [section])

    let sheet = SectionDraft(section: held)
    var draft = sheet.start
    #expect(draft.isNewer && !sheet.canSave(draft, []), "there is nothing to save yet")
    draft.value = TemplateCondition(key: "weekday", .equals)
    #expect(!sheet.canSave(draft, []), "one that is half made replaces nothing")
    #expect(try await future.member("condition", in: "attributes", of: section.ref) == condition)
    draft.value = TemplateCondition(key: "weekday", .equals, "Friday")
    #expect(sheet.canSave(draft, []))
    model.setCondition(draft.value, of: held)
    try await LibraryBench.until { try await future.member("condition", in: "attributes", of: section.ref) == TemplateCondition(key: "weekday", .equals, "Friday").stored }
  }

  @Test func shouldShowATemplateOfAKindItCannotUse() async throws {
    let id = TemplateID.new()
    let names = ["name": "Tour", "variant": "wizard", "icon": ["hologram": 1], "root": template.root.stored, "rank": template.rank.stored] as [String: JSONValue]
    try await future.write(names, to: id.ref)
    func stored() async throws -> TemplateRecord { try #require(try await workspace.read { try $0.template(id) }) }
    let present = try await stored()
    #expect(present.variant.known == nil && present.hasUnknownIcon)
    let model = TemplateModel(id: id, services: model.services, window: model.window)
    let name = model.name(present)
    name.text = "Tours"
    await name.save()
    #expect(try await stored().name == "Tours")
    #expect(try await future.fields(["variant", "icon"], of: id.ref) == ["variant": "wizard", "icon": ["hologram": 1]])
    model.setIcon(.emoji("🌱"))
    try await LibraryBench.until { try await !stored().hasUnknownIcon }
  }
}
