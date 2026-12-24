import FolioCore

nonisolated extension HistoryAccessibilityID {
  static func version(_ version: VersionID) -> String { "folio.history.versions.version.row.\(RowKey.make(version.uuid))" }
  static func conflict(_ conflict: ConflictID) -> String { "folio.history.conflicts.conflict.row.\(RowKey.make(conflict.uuid))" }
  static func showOnPage(_ conflict: ConflictID) -> String { "folio.history.conflicts.show-on-page.row.\(RowKey.make(conflict.uuid))" }
  static func settleAll(_ page: PageID) -> String { "folio.history.conflicts.settle-all.row.\(RowKey.make(page.uuid))" }
  static func settleAll(_ page: PageID, _ choice: ConflictChoice) -> String { "folio.history.conflicts.settle-all-\(name(of: choice)).row.\(RowKey.make(page.uuid))" }
  static func settle(_ conflict: ConflictID, _ choice: ConflictChoice) -> String { "folio.history.conflicts.\(name(of: choice)).row.\(RowKey.make(conflict.uuid))" }
  static func recovered(_ page: PageID) -> String { "folio.history.recovered.page.row.\(RowKey.make(page.uuid))" }
  static func recoveredOpen(_ page: PageID) -> String { "folio.history.recovered.open.row.\(RowKey.make(page.uuid))" }
  static func recoveredDismiss(_ page: PageID) -> String { "folio.history.recovered.dismiss.row.\(RowKey.make(page.uuid))" }

  private static func name(of choice: ConflictChoice) -> String {
    switch choice {
    case .keepCurrent: "keep-current"
    case .useKept: "use-other"
    case .keepBoth: "keep-both"
    }
  }
}
