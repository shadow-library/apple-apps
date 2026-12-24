import Foundation

nonisolated enum SharedAccessibilityID {
  static let imageTryAgain = "folio.shared.image.try-again"
  static let dateStart = "folio.shared.date.start"
  static let dateEnd = "folio.shared.date.end"
  static let dateHasEnd = "folio.shared.date.has-end"
  static let dateHasTime = "folio.shared.date.has-time"
  static let dateToday = "folio.shared.date.today"
  static let dateClear = "folio.shared.date.clear"
  static let newerNote = "folio.shared.newer.note"
  static let newerChoice = "folio.shared.newer.choice"

  static func color(_ key: String) -> String { "folio.shared.color.swatch.row.\(key)" }

  static let fixed: [String] = [imageTryAgain, dateStart, dateEnd, dateHasEnd, dateHasTime, dateToday, dateClear, newerNote, newerChoice]
}
