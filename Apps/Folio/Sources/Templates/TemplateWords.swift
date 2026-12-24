import FolioCore
import Foundation

nonisolated extension TemplateLanguage {
  /// The device's way of writing dates, numbers and names of days, for everything templates fill in.
  static var device: TemplateLanguage {
    TemplateLanguage(.autoupdatingCurrent, yes: String(localized: "Yes", table: "Templates"), no: String(localized: "No", table: "Templates"))
  }
}

nonisolated enum TemplateWords {
  /// The owner's name for a template, or what stands in for one that has none yet.
  static func name(_ name: String) -> String {
    name.isEmpty ? String(localized: "Untitled template", table: "Templates") : name
  }

  static func pageTitle(_ title: String) -> String {
    title.isEmpty ? String(localized: "Untitled", table: "Templates") : title
  }

  /// Dates in sentences are always written out, unlike the "Today" of a list.
  static func day(_ day: CivilDate, from today: CivilDate, locale: Locale = .autoupdatingCurrent) -> String {
    var style = Date.FormatStyle(locale: locale, timeZone: .gmt).month(.wide).day()
    if day.year != today.year { style = style.year() }
    return day.date(in: .gmt).formatted(style)
  }

  static func weekdayAndDay(_ day: CivilDate, from today: CivilDate, locale: Locale = .autoupdatingCurrent) -> String {
    var style = Date.FormatStyle(locale: locale, timeZone: .gmt).weekday(.wide).month(.wide).day()
    if day.year != today.year { style = style.year() }
    return day.date(in: .gmt).formatted(style)
  }

  static func repeats(_ rule: RecurrenceRule) -> String {
    rule.isPaused ? String(localized: "Paused", table: "Templates") : every(rule)
  }

  static func every(_ rule: RecurrenceRule) -> String {
    let every = rule.interval
    return switch rule.frequency {
    case .daily: String(localized: "Every \(every) days", table: "Templates")
    case .weekly: String(localized: "Every \(every) weeks", table: "Templates")
    case .monthly: String(localized: "Every \(every) months", table: "Templates")
    case .yearly: String(localized: "Every \(every) years", table: "Templates")
    }
  }
}

nonisolated extension FormFieldType {
  var title: String {
    switch self {
    case .text: String(localized: "Text", table: "Templates")
    case .longText: String(localized: "Long text", table: "Templates")
    case .number: String(localized: "Number", table: "Templates")
    case .date: String(localized: "Date", table: "Templates")
    case .choice: String(localized: "Choice", table: "Templates")
    case .toggle: String(localized: "Yes or no", table: "Templates")
    }
  }

  var systemImage: String {
    switch self {
    case .text: "textformat"
    case .longText: "text.alignleft"
    case .number: "number"
    case .date: "calendar"
    case .choice: "list.bullet"
    case .toggle: "switch.2"
    }
  }
}

nonisolated extension RecurrenceFrequency {
  var title: String {
    switch self {
    case .daily: String(localized: "Daily", table: "Templates")
    case .weekly: String(localized: "Weekly", table: "Templates")
    case .monthly: String(localized: "Monthly", table: "Templates")
    case .yearly: String(localized: "Yearly", table: "Templates")
    }
  }
}

nonisolated extension GalleryGroup {
  var title: String {
    switch self {
    case .work: String(localized: "Work", table: "Templates")
    case .planning: String(localized: "Planning", table: "Templates")
    case .personal: String(localized: "Personal", table: "Templates")
    }
  }
}

nonisolated extension TemplateVariant {
  var pageVariant: PageVariant { self == .database ? .database : .page }

  var systemImage: String {
    switch self {
    case .page: "doc.text"
    case .database: "tablecells"
    case .block: "square.on.square"
    }
  }
}
