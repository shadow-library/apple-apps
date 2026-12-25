import Foundation
import ShadowCore
import ShadowUITesting

enum FolioFlows {
  static let app = "Folio"

  static let empty = launch("empty")
  static let workspace = launch("workspace")
  static let large = launch("large")
  static let uneven = launch("uneven")
  /// The large workspace writes three thousand pages before its first screen.
  static let largeTimeout: TimeInterval = 90

  /// Monday, June 15, 2026, ten in the morning where the workspace lives. With a later clock the page in the trash has expired, and upkeep deletes it.
  static let now = Date(timeIntervalSince1970: 1_781_510_400)

  static func launch(_ scenario: String, vault: UITestLaunchOptions.Vault = .memory) -> UITestLaunch {
    UITestLaunch(scenario: scenario, clock: .fixed(now, .running), timeZone: TimeZone(identifier: "Europe/Berlin"), vault: vault)
  }
}

/// The ids FolioCore's scenarios give their content (`FolioUITestScenario.id`), which the UI-test target cannot link; a drift fails the flows loudly.
enum Seeded {
  private static let domain = "com.shadow.library.foliocore.uitest"

  static func page(_ key: String) -> String { id("fo_page", key) }
  static func block(_ page: String, _ key: String) -> String { id("fo_block", "\(page).\(key)") }
  static func tag(_ key: String) -> String { id("fo_tag", key) }
  static func property(_ database: String, _ key: String) -> String { id("fo_property", "\(database).\(key)") }
  static func option(_ database: String, _ property: String, _ key: String) -> String { id("fo_option", "\(database).\(property).\(key)") }
  static func view(_ database: String, _ key: String) -> String { id("fo_view", "\(database).\(key)") }
  static func template(_ key: String) -> String { id("fo_template", key) }
  static func version(_ key: String) -> String { id("fo_version", key) }
  static func conflict(_ key: String) -> String { id("fo_conflict", key) }

  static func id(_ kind: String, _ key: String, in scenario: String = "workspace") -> String {
    RowKey.make(derivedID(domain, "\(scenario).\(kind).\(key)"))
  }
}

/// The identifiers the app builds from its own ids, in the files whose names end in `AccessibilityID+Folio.swift`, which import FolioCore and so stay out of this
/// target.
enum FolioRow {
  static let outline = "folio.library.sidebar.page.row."
  static func outline(_ page: String) -> String { outline + page }
  static func expand(_ page: String) -> String { "folio.library.sidebar.expand.row.\(page)" }
  static func favorite(_ page: String) -> String { "folio.library.sidebar.favorite.row.\(page)" }
  static func tag(_ tag: String) -> String { "folio.library.sidebar.tag.row.\(tag)" }
  static func taggedPage(_ page: String) -> String { "folio.library.tag.page.row.\(page)" }
  static func trash(_ page: String) -> String { "folio.library.trash.page.row.\(page)" }
  static func trashRestore(_ page: String) -> String { "folio.library.trash.restore.row.\(page)" }
  static func trashDelete(_ page: String) -> String { "folio.library.trash.delete.row.\(page)" }
  static func place(_ container: String) -> String { "folio.library.picker.place.row.\(container)" }
  static func chip(_ tag: String) -> String { "folio.library.page-tags.chip.row.\(tag)" }
  static let chips = "folio.library.page-tags.chip.row."

  static func breadcrumb(_ page: String) -> String { "folio.page.breadcrumb.page.row.\(page)" }
  static func folderPage(_ page: String) -> String { "folio.page.folder.page.row.\(page)" }
  /// A page that links to the one on screen.
  static func linkingPage(_ page: String) -> String { "folio.page.mentions.page.row.\(page)" }
  static let subpages = "folio.page.text.subpage.row."

  /// A heading in the page's outline.
  static func heading(_ block: String) -> String { "folio.page.outline.heading.row.\(block)" }

  static func text(_ block: String) -> String { BlocksAccessibilityID.part(.text, block) }
  static let texts = BlocksAccessibilityID.part(.text, "")
  static let checks = BlocksAccessibilityID.part(.check, "")
  static let tables = BlocksAccessibilityID.part(.table, "")
  static let pageLinks = BlocksAccessibilityID.part(.open, "")
  static let tableCells = "folio.blocks.table.cell.row."

  static let cells = "folio.layouts.table.cell.row."
  /// A cell of the table of tasks: the title's, or a property's by its key.
  static func cell(_ row: String, _ property: String? = nil) -> String {
    DatabaseLayoutsAccessibilityID.tableCell(Seeded.page(row), property.map { Seeded.property("tasks", $0) } ?? "title")
  }
  static let titleColumn = DatabaseLayoutsAccessibilityID.tableColumn("title")
  static func column(_ database: String, _ property: String) -> String { DatabaseLayoutsAccessibilityID.tableColumn(Seeded.property(database, property)) }
  static func card(_ row: String) -> String { DatabaseLayoutsAccessibilityID.card(Seeded.page(row)) }
  static func listRow(_ row: String) -> String { DatabaseLayoutsAccessibilityID.listRow(Seeded.page(row)) }
  static func value(_ database: String, _ property: String) -> String { DatabaseAccessibilityID.rowPanelValue(Seeded.property(database, property)) }
  static func choice(_ database: String, _ property: String, _ option: String) -> String {
    DatabaseAccessibilityID.choice(Seeded.option(database, property, option))
  }

  static func hit(_ page: String) -> String { "folio.search.results.page.row.\(page)" }
  static func match(_ page: String, _ block: String) -> String { "folio.search.results.match.row.\(RowKey.make("\(page)/\(block)"))" }
  static func quickPage(_ page: String) -> String { "folio.search.palette.result.row.\(RowKey.make("page/\(page)"))" }

  static func version(_ version: String) -> String { "\(versions)\(version)" }
  static let versions = "folio.history.versions.version.row."
  static func conflict(_ conflict: String) -> String { "folio.history.conflicts.conflict.row.\(conflict)" }
  static func keepCurrent(_ conflict: String) -> String { "folio.history.conflicts.keep-current.row.\(conflict)" }
  static func useOther(_ conflict: String) -> String { "folio.history.conflicts.use-other.row.\(conflict)" }

  static func template(_ template: String) -> String { "\(templates)\(template)" }
  static let templates = "folio.templates.list.card.row."
  static func repeating(_ template: String) -> String { "folio.templates.list.repeating.row.\(template)" }
  static func gallery(_ template: String) -> String { "folio.templates.gallery.card.row.\(RowKey.make(template))" }
  static func galleryAdd(_ template: String) -> String { "folio.templates.gallery.add.row.\(RowKey.make(template))" }
  static let backups = "folio.transfer.backups.backup.row."
  /// A kind of thing an import left out or changed, as `ImportWarning` names it, with hyphens.
  static func finding(_ kind: String) -> String { "folio.import.findings.kind.row.\(RowKey.make(kind))" }

  static func pickerEntry(_ template: String) -> String { "folio.templates.picker.entry.row.\(template)" }
}
