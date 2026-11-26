import Foundation

nonisolated enum HealthAccessibilityID {
  static let readNow = "memoir.health.reading.read-now"
  static let note = "memoir.health.reading.note"
  static let otherReader = "memoir.health.reading.other-reader"
  static let failure = "memoir.health.reading.failure"
  static let importProblem = "memoir.health.reading.import-problem"
  static let takeoverConfirm = "memoir.health.reading.takeover-confirm"
  static let takeoverCancel = "memoir.health.reading.takeover-cancel"

  static let fixed: [String] = [readNow, note, otherReader, failure, importProblem, takeoverConfirm, takeoverCancel]

  static func noData(_ key: String) -> String { "memoir.health.no-data.row.\(slug(key))" }
  static func openSettings(_ key: String) -> String { "memoir.health.no-data.open-settings.row.\(slug(key))" }
  static func metric(_ key: String) -> String { "memoir.health.reading.metric.\(slug(key))" }

  private static func slug(_ key: String) -> String {
    String(String.UnicodeScalarView(key.lowercased().unicodeScalars.map { ("a"..."z").contains($0) || ("0"..."9").contains($0) ? $0 : "-" }))
  }
}
