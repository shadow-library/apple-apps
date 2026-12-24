import FolioCore
import Foundation

nonisolated enum RepeatingWords {
  static func line(_ item: RecurringPages.Item, today: CivilDate) -> String {
    let made = item.day.flatMap { day in item.page.map { _ in made(from: item.template.name, on: day, today: today) } }
    let next = next(item.next, rule: item.template.recurrence, today: today)
    return [made, next].compactMap(\.self).joined(separator: " · ")
  }

  static func made(from name: String, on day: CivilDate, today: CivilDate) -> String {
    let name = TemplateWords.name(name)
    if day == today { return String(localized: "Made from \(name) today", table: "Templates") }
    return String(localized: "Made from \(name) on \(TemplateWords.day(day, from: today))", table: "Templates")
  }

  static func next(_ day: CivilDate?, rule: RecurrenceRule?, today: CivilDate) -> String {
    if rule?.isPaused == true { return String(localized: "Paused", table: "Templates") }
    if rule?.unknownFrequency != nil { return String(localized: NewerVersion.name) }
    guard let day else { return String(localized: "Ended", table: "Templates") }
    return String(localized: "Next on \(TemplateWords.day(day, from: today))", table: "Templates")
  }
}
