import FolioCore

extension TemplateModel {
  nonisolated struct Shown: Equatable, Sendable {
    let detail: TemplateDetail
    let content: TemplateContent
    let sections: [TemplateSection]
    /// The page its pages go to; nil for the top of the workspace.
    let destination: PageSummary?
    /// The database whose rows it makes.
    let database: PageSummary?
    /// Whether new rows of that database start from it.
    let isUsual: Bool
    let repeating: RecurringPages.Item?

    var template: TemplateRecord { detail.template }
  }

  nonisolated enum Standing: Equatable, Sendable {
    case shown(Shown)
    /// The template is here and its page is still on its way from another device.
    case waiting(name: String)
    case gone(canRestore: Bool)

    static func load(_ id: TemplateID, on today: CivilDate, in reads: IndexReads) throws -> Standing {
      guard let template = try reads.template(id) else {
        return .gone(canRestore: try DeletedTemplates.load(in: reads).templates.contains { $0.id == id })
      }
      guard try reads.page(template.root) != nil, let detail = try TemplateDetail.load(id, in: reads) else { return .waiting(name: template.name) }
      let content = try TemplateContent.load(id, in: reads)
      let summary = { (page: PageID?) throws -> PageSummary? in try page.flatMap { try reads.page($0) }.map(PageSummary.init) }
      let usual = try template.database.flatMap { try RowTemplates.load(for: $0, in: reads).defaultTemplate }
      let repeating = template.recurrence == nil ? nil : try RecurringPages.load(on: today, in: reads).items.first { $0.id == id }
      return .shown(
        Shown(
          detail: detail, content: content, sections: TemplateSection.all(in: content), destination: try summary(detail.destination), database: try summary(template.database),
          isUsual: usual == id, repeating: repeating))
    }
  }
}
