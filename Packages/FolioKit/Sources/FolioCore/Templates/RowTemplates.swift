extension PageLayout {
  /// The template a new row of a database starts from. It counts only while it is a live template of that database, which `RowTemplates` checks.
  public var defaultTemplate: TemplateID? {
    get { value("default_template") }
    set { set("default_template", newValue) }
  }
}

/// A template as a list shows it.
public struct TemplateSummary: Sendable, Equatable, Identifiable {
  public let id: TemplateID
  /// Nil for a kind only a newer version knows: it can be deleted, but not used.
  public let variant: TemplateVariant?
  public let name: String
  public let icon: PageIcon?
  public let summary: String
  /// The page that holds its content.
  public let root: PageID
  public let database: PageID?
  /// Whether it asks questions before it is used.
  public let hasForm: Bool
  public let recurrence: RecurrenceRule?

  init(_ template: TemplateRecord) {
    id = template.id
    variant = template.variant.known
    name = template.name
    icon = template.icon
    summary = template.summary
    root = template.root
    database = template.database
    hasForm = !template.form.isEmpty
    recurrence = template.recurrence
  }
}

/// The templates offered everywhere, in the owner's order. Observe `template`.
public struct TemplateList: Sendable, Equatable {
  public let templates: [TemplateSummary]

  /// What a page can be made from.
  public var pages: [TemplateSummary] { templates.filter { $0.variant == .page || $0.variant == .database } }
  public var reusableBlocks: [TemplateSummary] { templates.filter { $0.variant == .block } }

  public static func load(in reads: IndexReads) throws(FolioError) -> TemplateList {
    TemplateList(templates: try reads.records(TemplateRecord.self, owner: "").map(TemplateSummary.init))
  }
}

/// The templates of a database's rows, in the owner's order. Observe `template` and `page`.
public struct RowTemplates: Sendable, Equatable {
  public let templates: [TemplateSummary]
  /// What a new row starts from; nil makes it empty.
  public let defaultTemplate: TemplateID?

  public static func load(for database: PageID, in reads: IndexReads) throws(FolioError) -> RowTemplates {
    let templates = try reads.records(TemplateRecord.self, owner: database.text).map(TemplateSummary.init)
    let chosen = try reads.page(database)?.layout.defaultTemplate
    return RowTemplates(templates: templates, defaultTemplate: templates.first { $0.id == chosen && $0.variant == .page }?.id)
  }
}

/// One template for its own screen: its record, what its texts ask for, and where it stands. Observe `template`, `page`, `block`, `cell` and `property`.
public struct TemplateDetail: Sendable, Equatable {
  public let template: TemplateRecord
  public let inspection: TemplateInspection
  /// Why the template cannot make its pages by itself, when it has a rule that is not paused.
  public let recurrenceProblem: FolioError.Code?
  /// The page, folder or database its pages go to; nil for the top of the workspace, also when the one it names is gone or in the trash.
  public let destination: PageID?

  public static func load(_ id: TemplateID, in reads: IndexReads) throws(FolioError) -> TemplateDetail? {
    guard let template = try reads.template(id) else { return nil }
    guard try reads.page(template.root) != nil else { throw .templateContentAbsent(id) }
    let content = try TemplateContent.load(template, in: reads)
    var problem: FolioError.Code?
    do throws(FolioError) { try template.checkRecurrence() } catch { problem = error.reason }
    return TemplateDetail(
      template: template, inspection: TemplateInspector.inspect(content), recurrenceProblem: problem, destination: try RecurringTemplates.home(of: template, reads)?.parent)
  }
}
