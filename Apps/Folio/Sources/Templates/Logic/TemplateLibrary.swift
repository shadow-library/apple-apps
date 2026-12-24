import FolioCore

extension TemplatesModel {
  /// The owner's templates and what their screen says beside them.
  nonisolated struct Library: Equatable, Sendable {
    /// Templates of one database's rows.
    nonisolated struct Rows: Equatable, Sendable, Identifiable {
      let database: PageSummary
      let templates: [TemplateSummary]
      let usual: TemplateID?

      var id: PageID { database.id }
    }

    let templates: [TemplateSummary]
    let rows: [Rows]
    let repeating: [RecurringPages.Item]
    let deletedCount: Int

    var isEmpty: Bool { templates.isEmpty && rows.isEmpty }

    static func load(on today: CivilDate, in reads: IndexReads) throws -> Library {
      var databases = [PageID]()
      for database in try reads.templates().compactMap(\.database) where !databases.contains(database) { databases.append(database) }
      let rows = try databases.compactMap { id -> Rows? in
        // A database inside a template has its rows' templates there, not among the owner's.
        guard try reads.isLive(id), let page = try reads.page(id) else { return nil }
        let loaded = try RowTemplates.load(for: id, in: reads)
        return Rows(database: PageSummary(page), templates: loaded.templates, usual: loaded.defaultTemplate)
      }
      let shown = Set(rows.flatMap(\.templates).map(\.id))
      let repeating = try RecurringPages.load(on: today, in: reads).items.filter { $0.template.database == nil || shown.contains($0.template.id) }
      return Library(
        templates: try TemplateList.load(in: reads).templates, rows: rows, repeating: repeating, deletedCount: try DeletedTemplates.load(in: reads).templates.count)
    }
  }
}
