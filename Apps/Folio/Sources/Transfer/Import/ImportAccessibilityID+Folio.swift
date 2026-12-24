import FolioCore

nonisolated extension ImportAccessibilityID {
  /// One kind of thing that was left out or changed.
  static func finding(_ kind: ImportFinding.Kind) -> String { "folio.import.findings.kind.row.\(RowKey.make(key(kind)))" }

  private static func key(_ kind: ImportFinding.Kind) -> String {
    switch kind {
    case .warning(let kind): kind.rawValue.replacing("_", with: "-")
    case .backupAside: "backup-aside"
    case .pagesUnreadable: "pages-unreadable"
    case .attachmentAbsent: "attachment-absent"
    }
  }
}
