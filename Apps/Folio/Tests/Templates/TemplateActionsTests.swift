import FolioCore
import ShadowDesignSystem
import Testing

@testable import Folio

@Suite("What is done with templates", TestTimeLimit.quick)
@MainActor
struct TemplateActionsTests {
  private let workspace: FolioWorkspace
  private let services: FolioServices
  private let window = FolioWindowModel()

  init() throws {
    workspace = try TemplateBench.workspace()
    services = LibraryServices.make(workspace, defaults: try LibraryBench.defaults())
    window.navigator.layout = .columns
  }

  @Test func shouldGiveThePageTheTitleTypedForABuiltInTemplate() async throws {
    let model = TemplatePickerModel(target: .newPage(.workspace), chosen: .gallery(.readingList), services: services, window: window)
    await model.load()
    #expect(model.offersTitle)
    model.title = "Winter books"
    #expect(await model.create())
    let made = try #require(window.navigator.page)
    #expect(try await workspace.read { reads in try reads.page(made)?.title } == "Winter books")
  }

  @Test func shouldAskBeforeAReusableBlockThatPagesShowIsDeleted() async throws {
    let writes = TemplateWrites(workspace)
    let (shown, unused) = (try await writes.create(.block, named: "Shown"), try await writes.create(.block, named: "Unused"))
    let pages = PageWrites(workspace)
    let page = try await pages.createPage(PageDraft(title: "Plan")).page
    let trashed = try await pages.createPage(PageDraft(title: "Old")).page
    for page in [page, trashed] { _ = try await SyncedBlocks(workspace).insert(shown.id, into: page) }
    _ = try await pages.trash([trashed])
    let model = TemplatesModel(services: services, window: window)
    let blocks = try await workspace.read { reads in try TemplateList.load(in: reads).templates }
    model.delete(try #require(blocks.first { $0.id == unused.id }))
    try await LibraryBench.until { try await isGone(unused.id) }
    #expect(model.deleting == nil)
    let summary = try #require(blocks.first { $0.id == shown.id })
    model.delete(summary)
    try await LibraryBench.until { model.deleting != nil }
    #expect(try await !isGone(shown.id))
    #expect(model.deleting?.id == shown.id && model.deletingUses == 1)
    model.delete(summary, isConfirmed: true)
    try await LibraryBench.until { try await isGone(shown.id) }
  }

  @Test func shouldPutADeletedQuestionBackInItsPlace() async throws {
    let writes = TemplateWrites(workspace)
    let template = try await writes.create(.page, named: "Visit").id
    let fields = ["who", "where", "when"].map { FormField(key: $0, label: $0, type: .text) }
    try await writes.setForm(fields, of: template)
    let stored = try #require(try await workspace.read { reads in try reads.template(template) })
    let model = TemplateModel(id: template, services: services, window: window)
    model.deleteQuestion("where", of: stored)
    try await LibraryBench.until { window.toasts.current != nil }
    #expect(try await keys(of: template) == ["who", "when"])
    try #require(window.toasts.current?.action).perform()
    try await LibraryBench.until { try await keys(of: template) == ["who", "where", "when"] }
    #expect(window.failure == nil)
  }

  private func isGone(_ template: TemplateID) async throws -> Bool {
    try await workspace.read { reads in try TemplateList.load(in: reads).templates.allSatisfy { $0.id != template } }
  }

  private func keys(of template: TemplateID) async throws -> [String]? {
    try await workspace.read { reads in try reads.template(template)?.form.map(\.key) }
  }
}
