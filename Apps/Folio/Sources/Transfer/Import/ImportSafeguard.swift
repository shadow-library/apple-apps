import FolioCore

/// Which imports the workspace is backed up before (`AutomaticBackups`). A small one is undone as easily by hand.
nonisolated enum ImportSafeguard {
  static let largeRecords = 100

  static func isNeeded(for totals: ImportTotals) -> Bool { totals.records >= largeRecords }
}

nonisolated extension FolioError.Code {
  static let importUnguarded: Self = "folio.import.no_backup"
}
