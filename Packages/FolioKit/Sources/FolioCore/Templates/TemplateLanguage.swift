import Foundation

/// The words and forms a filled-in template writes dates, numbers and yes or no with. The app makes one from the device's locale.
public struct TemplateLanguage: Sendable, Equatable {
  /// January first, as they are written inside a date.
  public var months: [String]
  /// As they are written alone, which some languages do differently.
  public var standaloneMonths: [String]
  public var shortMonths: [String]
  /// Monday first.
  public var weekdays: [String]
  public var shortWeekdays: [String]
  public var morning: String
  public var afternoon: String
  /// How a date is written that names no format of its own.
  public var datePattern: String
  public var timePattern: String
  public var decimalSeparator: String
  public var yes: String
  public var no: String

  public static let english = TemplateLanguage(
    months: ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"],
    shortMonths: ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"],
    weekdays: ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"], shortWeekdays: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"])

  public init(
    months: [String], standaloneMonths: [String]? = nil, shortMonths: [String], weekdays: [String], shortWeekdays: [String], morning: String = "AM", afternoon: String = "PM",
    datePattern: String = "MMMM d, yyyy", timePattern: String = "h:mm a", decimalSeparator: String = ".", yes: String = "Yes", no: String = "No"
  ) {
    self.months = months
    self.standaloneMonths = standaloneMonths ?? months
    self.shortMonths = shortMonths
    self.weekdays = weekdays
    self.shortWeekdays = shortWeekdays
    self.morning = morning
    self.afternoon = afternoon
    self.datePattern = datePattern
    self.timePattern = timePattern
    self.decimalSeparator = decimalSeparator
    self.yes = yes
    self.no = no
  }

  public init(_ locale: Locale, yes: String = "Yes", no: String = "No") {
    var components = Locale.Components(locale: locale)
    components.calendar = .gregorian
    let locale = Locale(components: components)
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = locale
    func mondayFirst(_ names: [String]) -> [String] { Array(names.dropFirst() + names.prefix(1)) }
    self.init(
      months: calendar.monthSymbols, standaloneMonths: calendar.standaloneMonthSymbols, shortMonths: calendar.shortMonthSymbols, weekdays: mondayFirst(calendar.weekdaySymbols),
      shortWeekdays: mondayFirst(calendar.shortWeekdaySymbols), morning: calendar.amSymbol, afternoon: calendar.pmSymbol,
      datePattern: Self.pattern("yMMMMd", locale) ?? "yyyy-MM-dd", timePattern: Self.pattern("jmm", locale) ?? "HH:mm", decimalSeparator: locale.decimalSeparator ?? ".", yes: yes,
      no: no)
  }

  func text(of date: DateValue) -> String {
    let first = text(of: date.start, date.startMinute)
    guard let end = date.end else { return first }
    return first + " – " + text(of: end, date.endMinute)
  }

  var date: DatePattern { DatePattern(datePattern) ?? Self.plainDate }
  var time: DatePattern { DatePattern(timePattern) ?? Self.plainTime }

  private static let plainDate = DatePattern(parts: [.field("y", 4), .literal("-"), .field("M", 2), .literal("-"), .field("d", 2)])
  private static let plainTime = DatePattern(parts: [.field("H", 2), .literal(":"), .field("m", 2)])

  private func text(of day: CivilDate, _ minute: Int?) -> String {
    let words = date.text(for: DateValue(day), in: self)
    return minute.map { words + " " + time.text(for: DateValue(day, minute: $0), in: self) } ?? words
  }

  private static func pattern(_ template: String, _ locale: Locale) -> String? {
    DateFormatter.dateFormat(fromTemplate: template, options: 0, locale: locale).flatMap { DatePattern($0) == nil ? nil : $0 }
  }
}
