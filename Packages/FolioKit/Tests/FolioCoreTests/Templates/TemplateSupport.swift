import Foundation
import ShadowCore

@testable import FolioCore

extension CivilDate {
  /// A day written as `2026-03-09`; the first day there is for anything else, which no test uses.
  static func on(_ text: String) -> CivilDate { CivilDate(text) ?? CivilDate(dayNumber: .min / 2) }
}

extension TemplateContext {
  /// Monday, 9 March 2026, 9:05.
  static let sample = TemplateContext(day: .on("2026-03-09"), minute: 545, madeAt: 1_000, language: .english, parentTitle: "Projects")
}

extension TestDesk {
  var templates: TemplateWrites { TemplateWrites(workspace) }
  var runner: TemplateRunner { TemplateRunner(workspace, language: .english) }
  var synced: SyncedBlocks { SyncedBlocks(workspace) }
  var recurring: RecurringTemplates { RecurringTemplates(workspace, language: .english) }

  func page(_ id: PageID) async throws -> PageRecord? { try await workspace.read { try $0.page(id) } }
  func pages(in container: PageContainer = .workspace) async throws -> [PageRecord] { try await workspace.read { try $0.pages(in: container) } }
  func texts(of page: PageID) async throws -> [String] {
    let tree = try await blocks(of: page)
    return tree.ordered.compactMap { tree[$0]?.text.plain }
  }

  func editPage(_ id: PageID, _ change: @escaping @Sendable (inout PageRecord) -> Void) async throws {
    try await workspace.write { _, transaction in _ = try PageRecord.edit(id, in: &transaction) { change(&$0) } }
  }

  /// A page template with a title and lines.
  func addTemplate(_ name: String, title: String = "", _ branches: [BlockBranch] = [], form: [FormField] = [], for database: PageID? = nil) async throws -> TemplateRecord {
    let template = try await templates.create(.page, named: name, for: database)
    try await editPage(template.root) { $0.title = title }
    try await edit(template.root) { $0.insert(branches, at: BlockPosition(index: 0)) }
    if !form.isEmpty { try await templates.setForm(form, of: template.id) }
    return template
  }

  /// A reusable block with lines.
  func addReusable(_ name: String, _ lines: [String]) async throws -> TemplateRecord {
    let template = try await templates.create(.block, named: name)
    let branches = lines.map { BlockBranch(Block(.paragraph, RichText($0))) }
    try await edit(template.root) { $0.insert(branches, at: BlockPosition(index: 0)) }
    return template
  }

  func purge(_ page: PageID) async throws {
    try await workspace.write { _, transaction in
      for block in try IndexReads(transaction).blocks(of: page).ordered { try BlockRecord.purge(block.ref, in: &transaction) }
      try PageRecord.purge(page.ref, in: &transaction)
    }
  }
}

func reason(_ body: () async throws -> Void) async -> FolioError.Code? {
  do {
    try await body()
    return nil
  } catch {
    return (error as? FolioError)?.reason
  }
}
