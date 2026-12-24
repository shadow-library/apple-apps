import Foundation
import ShadowCore

/// Any value as plain text, for a cell, a copy, a search or a file.
public struct ValueText: Sendable, Equatable {
  public enum Form: Hashable, Sendable {
    /// As the owner reads it: numbers and dates in the locale's way, with the property's number format.
    case display
    /// The same everywhere and readable back: `2026-03-09`, `1234.5` and `12%`.
    case data
  }

  public var form: Form
  public var locale: Locale
  /// The words for a check box.
  public var yes: String
  public var no: String
  /// What a page without a title is called.
  public var untitled: String
  private let names: ValueNames

  public init(_ lookup: DatabaseLookup, form: Form = .display, locale: Locale, yes: String = "Yes", no: String = "No", untitled: String = "") {
    self.init(names: lookup.names, form: form, locale: locale, yes: yes, no: no, untitled: untitled)
  }

  init(names: ValueNames, form: Form = .display, locale: Locale, yes: String = "Yes", no: String = "No", untitled: String = "") {
    self.names = names
    self.form = form
    self.locale = locale
    self.yes = yes
    self.no = no
    self.untitled = untitled
  }

  /// Empty for an empty value, and for an error, which only a screen words.
  public func string(for value: ComputedValue, as format: NumberFormat = .plain) -> String {
    switch value {
    case .empty, .error: ""
    case .text(let text): text
    case .number(let number): string(for: number, as: format)
    case .flag(let flag): flag ? yes : no
    case .date(let date): string(for: date)
    case .options(let ids): joined(ids.compactMap(names.option))
    case .pages(let ids): joined(ids.compactMap(names.page).map { $0.isEmpty ? untitled : $0 })
    case .tags(let ids): joined(ids.compactMap(names.tag))
    case .files(let files): joined(files.map(\.name))
    case .list(let values): joined(values.map { string(for: $0, as: format) })
    }
  }

  public func string(for value: ComputedValue, in field: DatabaseField) -> String { string(for: value, as: field.numberFormat) }

  public func string(for value: ComputedValue, of calculation: RollupFunction, in field: DatabaseField) -> String {
    string(for: value, as: field.numberFormat(of: calculation))
  }

  public func string(for number: Decimal, as format: NumberFormat) -> String {
    guard form == .display else { return format.style == .percent ? DecimalText.string(number * 100) + "%" : DecimalText.string(number) }
    let digits = format.decimals.map { $0...$0 }
    let rule = FloatingPointRoundingRule.toNearestOrAwayFromZero
    let numbers = Decimal.FormatStyle(locale: locale).rounded(rule: rule)
    switch format.style {
    case .plain: return number.formatted(numbers.grouping(.never).precision(.fractionLength(digits ?? 0...10)))
    case .grouped: return number.formatted(numbers.precision(.fractionLength(digits ?? 0...10)))
    case .percent: return number.formatted(Decimal.FormatStyle.Percent(locale: locale).rounded(rule: rule).precision(.fractionLength(digits ?? 0...2)))
    case .currency:
      guard let currency = format.currency, !currency.isEmpty else { return number.formatted(numbers.precision(.fractionLength(digits ?? 2...2))) }
      let style = Decimal.FormatStyle.Currency(code: currency, locale: locale).rounded(rule: rule)
      return number.formatted(digits.map { style.precision(.fractionLength($0)) } ?? style)
    }
  }

  public func string(for date: DateValue) -> String {
    guard form == .display else { return date.text }
    let start = string(for: date.start, date.startMinute)
    guard let end = date.end, end != date.start || date.endMinute != nil else { return start }
    guard end != date.start else { return start + " \u{2013} " + time(date.endMinute ?? 0, on: end) }
    return start + " \u{2013} " + string(for: end, date.endMinute)
  }

  /// A group's heading; nil for the rows without a value and for a status part, which the app names.
  public func string(for key: RowGroup.Key, in field: DatabaseField? = nil) -> String? {
    switch key {
    case .none, .status: nil
    case .date(let day, let granularity):
      switch granularity {
      case .day: string(for: day, nil)
      case .week: string(for: DateValue(day, end: day.adding(days: 6)))
      case .month: form == .data ? String(day.description.prefix(7)) : day.date(in: .gmt).formatted(style.month(.wide).year())
      case .year: form == .data ? String(day.description.prefix(4)) : day.date(in: .gmt).formatted(style.year())
      }
    default: string(for: key.value, as: field?.numberFormat ?? .plain)
    }
  }

  private var style: Date.FormatStyle { Date.FormatStyle(locale: locale, calendar: Self.calendar, timeZone: .gmt) }

  private static let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
  }()

  private func string(for day: CivilDate, _ minute: Int?) -> String {
    let days = style.year().month(.abbreviated).day()
    return day.date(minute: minute ?? 0, in: .gmt).formatted(minute == nil ? days : days.hour().minute())
  }

  private func time(_ minute: Int, on day: CivilDate) -> String { day.date(minute: minute, in: .gmt).formatted(style.hour().minute()) }

  private func joined(_ parts: [String]) -> String { parts.filter { !$0.isEmpty }.joined(separator: ", ") }
}
