import FolioCore
import Foundation

/// What a database can begin with. A kit only adds: a property whose name is there already stays as it is.
nonisolated enum DatabaseKit: String, CaseIterable, Identifiable {
  case tasks, projects, contacts, reading

  var id: Self { self }

  var name: LocalizedStringResource {
    switch self {
    case .tasks: LocalizedStringResource("Tasks", table: "Database")
    case .projects: LocalizedStringResource("Projects", table: "Database")
    case .contacts: LocalizedStringResource("Contacts", table: "Database")
    case .reading: LocalizedStringResource("Reading List", table: "Database")
    }
  }

  var symbol: String {
    switch self {
    case .tasks: "checklist"
    case .projects: "folder.badge.gearshape"
    case .contacts: "person.crop.circle"
    case .reading: "books.vertical"
    }
  }

  var views: [ViewLayout] {
    switch self {
    case .tasks: [.board, .calendar]
    case .projects: [.board, .timeline]
    case .contacts: [.gallery]
    case .reading: [.gallery, .board]
    }
  }

  var properties: [PropertyDraft] {
    let status = PropertyDraft(String(localized: "Status", table: "Database"), .status, options: DatabaseDefaults.statuses)
    switch self {
    case .tasks:
      return [
        status, PropertyDraft(String(localized: "Date", table: "Database"), .date),
        PropertyDraft(String(localized: "Priority", table: "Database"), .select, options: priorities),
      ]
    case .projects:
      return [
        status, PropertyDraft(String(localized: "Date", table: "Database"), .date), PropertyDraft(String(localized: "Budget", table: "Database"), .number, config: budget),
        PropertyDraft(String(localized: "Link", table: "Database"), .url),
      ]
    case .contacts:
      return [
        PropertyDraft(String(localized: "Email", table: "Database"), .email), PropertyDraft(String(localized: "Phone", table: "Database"), .phone),
        PropertyDraft(String(localized: "Company", table: "Database"), .text), PropertyDraft(String(localized: "Birthday", table: "Database"), .date),
      ]
    case .reading:
      return [
        status, PropertyDraft(String(localized: "Author", table: "Database"), .text), PropertyDraft(String(localized: "Pages", table: "Database"), .number),
        PropertyDraft(String(localized: "Link", table: "Database"), .url),
      ]
    }
  }

  private var priorities: [OptionDraft] {
    let names = [String(localized: "High", table: "Database"), String(localized: "Medium", table: "Database"), String(localized: "Low", table: "Database")]
    let colors: [FolioColor] = [.red, .yellow, .gray]
    return zip(names, colors).map { OptionDraft($0, color: $1) }
  }

  private var budget: PropertyConfig {
    var config = PropertyConfig()
    config.numberStyle = .currency
    config.currency = Currencies.own
    config.decimals = 0
    return config
  }

  /// Adds the kit's properties and views to a database. Also for a database that was just made elsewhere.
  @concurrent
  func apply(to database: PageID, in workspace: FolioWorkspace) async throws {
    let (names, layouts) = try await workspace.read { reads in
      (try reads.properties(of: database).map(\.name), try reads.views(of: database).compactMap(\.layout.known))
    }
    let writes = DatabaseWrites(workspace)
    for draft in properties where !names.contains(where: { $0.compare(draft.name, options: .caseInsensitive) == .orderedSame }) {
      _ = try await writes.addProperty(draft, to: database)
    }
    for layout in views where !layouts.contains(layout) { _ = try await writes.addView("", layout, to: database) }
  }

  /// Kits are offered while a database has neither rows nor more than the two properties a new one is made with.
  static func suits(_ snapshot: DatabaseSnapshot) -> Bool {
    snapshot.totalRows == 0 && !snapshot.page.isLocked && snapshot.fields.count { if case .property = $0.key { true } else { false } } <= 2
  }
}
