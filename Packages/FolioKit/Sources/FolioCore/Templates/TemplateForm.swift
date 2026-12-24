import Foundation
import ShadowCore

public enum FormFieldType: String, CaseIterable, Hashable, Sendable {
  case text
  case longText = "long_text"
  case number
  case date
  case choice
  case toggle
}

/// One question a template asks before it makes a page. Its answer fills `{{key}}` and decides conditional sections.
public struct FormField: Hashable, Sendable, StoredValue, Identifiable {
  /// The name `{{…}}` uses: letters, digits and underscores.
  public var key: String
  public var label: String
  public var type: FormFieldType
  public var help: String
  public var isRequired: Bool
  public var choices: [String]
  /// Text, which may hold variables of its own, such as `{{today}}`.
  public var defaultText: String

  public var id: String { key }

  public init(key: String, label: String, type: FormFieldType = .text, help: String = "", required: Bool = false, choices: [String] = [], defaultText: String = "") {
    self.key = key
    self.label = label
    self.type = type
    self.help = help
    isRequired = required
    self.choices = choices
    self.defaultText = defaultText
  }

  public init?(stored: JSONValue) {
    guard let key = stored["key"]?.stringValue, let type = stored["type"]?.stringValue.flatMap(FormFieldType.init(rawValue:)) else { return nil }
    self.init(
      key: key, label: stored["label"]?.stringValue ?? key, type: type, help: stored["help"]?.stringValue ?? "", required: stored["required"]?.boolValue ?? false,
      choices: stored["choices"].flatMap([String].init(stored:)) ?? [], defaultText: stored["default"]?.stringValue ?? "")
  }

  public var stored: JSONValue {
    var members: [String: JSONValue] = ["key": .string(key), "label": .string(label), "type": .string(type.rawValue)]
    if !help.isEmpty { members["help"] = .string(help) }
    if isRequired { members["required"] = .bool(true) }
    if !choices.isEmpty { members["choices"] = choices.stored }
    if !defaultText.isEmpty { members["default"] = .string(defaultText) }
    return .object(members)
  }
}

public enum ConditionOperator: String, CaseIterable, Hashable, Sendable {
  case equals
  case notEquals = "not_equals"
  case contains
  case isAnswered = "is_answered"
  case isNotAnswered = "is_not_answered"
}

/// When a conditional section of a template stays.
public struct TemplateCondition: Hashable, Sendable, StoredValue {
  public var key: String
  public var comparison: ConditionOperator
  public var value: String

  public init(key: String, _ comparison: ConditionOperator, _ value: String = "") {
    self.key = key
    self.comparison = comparison
    self.value = value
  }

  public init?(stored: JSONValue) {
    guard let key = stored["key"]?.stringValue, let comparison = stored["is"]?.stringValue.flatMap(ConditionOperator.init(rawValue:)) else { return nil }
    self.init(key: key, comparison, stored["value"]?.stringValue ?? "")
  }

  public var stored: JSONValue { .object(["key": .string(key), "is": .string(comparison.rawValue), "value": .string(value)]) }
}

public enum RecurrenceFrequency: String, CaseIterable, Hashable, Sendable {
  case daily
  case weekly
  case monthly
  case yearly
}

/// The days a template makes a page on by itself. Each page's id derives from the template and the day, so two devices never make it twice.
public struct RecurrenceRule: Hashable, Sendable, StoredValue {
  public static let intervals = 1...366

  public var frequency: RecurrenceFrequency
  public var interval: Int
  /// ISO weekdays, 1 for Monday, for a weekly rule; empty takes the first day's.
  public var weekdays: [Int]
  public var start: CivilDate
  public var end: CivilDate?
  public var isPaused: Bool

  public init(_ frequency: RecurrenceFrequency, every interval: Int = 1, weekdays: [Int] = [], start: CivilDate, end: CivilDate? = nil, isPaused: Bool = false) {
    self.frequency = frequency
    self.interval = min(max(interval, Self.intervals.lowerBound), Self.intervals.upperBound)
    self.weekdays = Set(weekdays.filter { (1...7).contains($0) }).sorted()
    self.start = start
    self.end = end
    self.isPaused = isPaused
  }

  public init?(stored: JSONValue) {
    guard let frequency = stored["frequency"]?.stringValue.flatMap(RecurrenceFrequency.init(rawValue:)), let start = stored["start"].flatMap(CivilDate.init(stored:)) else {
      return nil
    }
    self.init(
      frequency, every: stored["interval"].flatMap(Int.init(stored:)) ?? 1, weekdays: stored["weekdays"].flatMap([Int].init(stored:)) ?? [], start: start,
      end: stored["end"].flatMap(CivilDate.init(stored:)), isPaused: stored["paused"]?.boolValue ?? false)
  }

  public var stored: JSONValue {
    var members: [String: JSONValue] = ["frequency": .string(frequency.rawValue), "interval": interval.stored, "start": start.stored]
    if !weekdays.isEmpty { members["weekdays"] = weekdays.stored }
    members["end"] = end?.stored
    if isPaused { members["paused"] = .bool(true) }
    return .object(members)
  }
}
