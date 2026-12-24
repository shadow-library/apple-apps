import FolioCore
import ShadowDesignSystem
import Testing

@testable import Folio

@MainActor
@Suite("Quick Note", TestTimeLimit.standard)
struct QuickNoteTests {
  private let workspace: FolioWorkspace
  private let actions: PageActions

  init() async throws {
    workspace = FolioWorkspace(try FolioStore.openInMemory())
    let window = FolioWindowModel()
    window.navigator.layout = .columns
    actions = PageActions(services: LibraryServices.make(workspace, defaults: try LibraryBench.defaults()), window: window)
  }

  private var navigator: FolioNavigator { actions.window.navigator }

  private func choose(_ template: TemplateID?) async throws { try await WorkspaceSettings(workspace).update { $0.quickNoteTemplate = template } }

  /// The page it opened, on whose title the test goes on.
  private func made() async throws -> PageRecord {
    let before = navigator.page
    actions.quickNote()
    try await LibraryBench.until { navigator.page != before }
    let page = try #require(navigator.page)
    return try #require(try await workspace.read { try $0.page(page) })
  }

  @Test("should make an empty page when no template was chosen")
  func shouldMakeAnEmptyPage() async throws {
    let page = try await made()
    #expect(page.title.isEmpty && page.place.container == .workspace && navigator.sheet == nil)
  }

  @Test("should begin with the chosen template, and with an empty page while that is deleted")
  func shouldUseTheTemplate() async throws {
    let writes = TemplateWrites(workspace)
    let source = try await PageWrites(workspace).createPage(PageDraft(title: "Morning")).page
    let template = try await writes.create(from: source, named: "Morning", including: TemplateParts()).id
    try await choose(template)
    #expect(try await made().title == "Morning")
    let pages = try await workspace.read { try TemplateList.load(in: $0).pages }
    let usual = SettingsWords.quickNote(nil, among: pages)
    #expect(SettingsWords.quickNote(template, among: pages) == usual)

    try await writes.delete(template)
    #expect(try await made().title.isEmpty)
    #expect(SettingsWords.quickNote(template, among: []) != usual, "the settings say why it is empty")
    #expect(try await WorkspaceSettings(workspace).current().quickNoteTemplate == template)

    try await writes.restore(template)
    #expect(try await made().title == "Morning")
  }

  @Test("should ask what the template asks before it makes a page")
  func shouldAskFirst() async throws {
    let writes = TemplateWrites(workspace)
    let template = try await writes.create(.page, named: "Meeting").id
    try await writes.setForm([FormField(key: "topic", label: "Topic", type: .text)], of: template)
    try await choose(template)
    actions.quickNote()
    try await LibraryBench.until { navigator.sheet != nil }
    #expect(navigator.sheet == .templatePicker(.newPage(.workspace), chosen: template))
    #expect(navigator.page == nil)
    #expect(try await workspace.read { try $0.pages(in: .workspace) }.isEmpty)
    let pages = try await workspace.read { try TemplateList.load(in: $0).pages }
    #expect(SettingsWords.quickNote(template, among: pages) != SettingsWords.quickNote(nil, among: pages))
  }
}
