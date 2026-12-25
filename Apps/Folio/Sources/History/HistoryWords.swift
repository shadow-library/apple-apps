import FolioCore
import Foundation

/// What history and conflicts call things.
nonisolated enum HistoryWords {
  static func title(_ title: String) -> String { title.isEmpty ? String(localized: "Untitled", table: "History") : title }

  static func day(_ date: Date, today: CivilDate) -> String { DateText.day(CivilDate(date, in: .current), today: today) }

  static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

  static func moment(_ date: Date, today: CivilDate) -> String { "\(day(date, today: today)), \(time(date))" }

  /// Nil for a version that says why it is there by its name, and for a reason a newer build made up.
  static func reason(of version: VersionSummary) -> String? {
    switch version.reason.known {
    case .automatic: String(localized: "Kept automatically", table: "History")
    case .beforeRestore: String(localized: "Kept before a restore", table: "History")
    case .named, nil: nil
    }
  }

  static func size(of version: VersionSummary) -> String {
    let blocks = String(localized: "\(version.blockCount) blocks", table: "History")
    return "\(blocks) \u{B7} \(Int64(version.bytes).formatted(.byteCount(style: .file)))"
  }

  /// As the menus of the page call them. Nil is one of a newer version.
  static func name(of type: BlockType?) -> String {
    switch type {
    case .paragraph: String(localized: "Text", table: "History")
    case .heading1: String(localized: "Heading 1", table: "History")
    case .heading2: String(localized: "Heading 2", table: "History")
    case .heading3: String(localized: "Heading 3", table: "History")
    case .bulleted: String(localized: "Bulleted List", table: "History")
    case .numbered: String(localized: "Numbered List", table: "History")
    case .todo: String(localized: "To-Do", table: "History")
    case .toggle: String(localized: "Toggle", table: "History")
    case .quote: String(localized: "Quote", table: "History")
    case .callout: String(localized: "Callout", table: "History")
    case .code: String(localized: "Code Block", table: "History")
    case .divider: String(localized: "Divider", table: "History")
    case .image: String(localized: "Image", table: "History")
    case .file: String(localized: "File", table: "History")
    case .bookmark: String(localized: "Web Bookmark", table: "History")
    case .table: String(localized: "Table", table: "History")
    case .tableRow: String(localized: "Table Row", table: "History")
    case .columns: String(localized: "Columns", table: "History")
    case .column: String(localized: "Column", table: "History")
    case .pageLink: String(localized: "Link to Page", table: "History")
    case .databaseView: String(localized: "View of a Database", table: "History")
    case .synced: String(localized: "Reusable Block", table: "History")
    case .conditional: String(localized: "Condition", table: "History")
    case .contents: String(localized: "Table of Contents", table: "History")
    case nil: String(localized: NewerVersion.name)
    }
  }

  static func name(of field: SnapshotDiff.Field) -> String {
    switch field {
    case .icon: String(localized: "Icon", table: "History")
    case .cover: String(localized: "Cover", table: "History")
    case .layout: String(localized: "Page options", table: "History")
    case .tags: String(localized: "Tags", table: "History")
    }
  }

  static func name(of subject: DefinitionChange.Subject) -> String {
    switch subject {
    case .property: String(localized: "Property", table: "History")
    case .option: String(localized: "Option", table: "History")
    case .view: String(localized: "View", table: "History")
    }
  }
}

/// One day's versions under one heading, the newest day first.
nonisolated struct VersionDay: Identifiable, Equatable {
  let day: CivilDate
  let versions: [VersionSummary]

  var id: Int { day.dayNumber }

  /// `versions` come newest first and stay so.
  static func days(of versions: [VersionSummary], in zone: TimeZone) -> [VersionDay] {
    var days = [VersionDay]()
    var current = [VersionSummary]()
    var day: CivilDate?
    for version in versions {
      let its = CivilDate(version.date, in: zone)
      if let day, day != its {
        days.append(VersionDay(day: day, versions: current))
        current = []
      }
      day = its
      current.append(version)
    }
    if let day { days.append(VersionDay(day: day, versions: current)) }
    return days
  }
}
