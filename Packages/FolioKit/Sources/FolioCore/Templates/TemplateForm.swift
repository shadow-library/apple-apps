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
public struct FormField: OpenObject, Identifiable {
  /// The name `{{…}}` uses: letters, digits and underscores.
  public var key: String
  public var label: String
  /// Text for a question of a type this build does not know, which `unknownType` names and which stays until another type is set.
  public var type: FormFieldType
  public var help: String
  public var isRequired: Bool
  public var choices: [String]
  /// Text, which may hold variables of its own, such as `{{today}}`.
  public var defaultText: String
  var rest = StoredRest()

  public var id: String { key }
  public var unknownType: String? { unread("type")?.stringValue }

  /// Takes the place of whatever is there, also when this build reads that as the very same.
  public mutating func setType(_ type: FormFieldType) {
    settle("type")
    self.type = type
  }

  public init(key: String, label: String, type: FormFieldType = .text, help: String = "", required: Bool = false, choices: [String] = [], defaultText: String = "") {
    self.key = key
    self.label = label
    self.type = type
    self.help = help
    isRequired = required
    self.choices = choices
    self.defaultText = defaultText
  }

  init?(members: [String: JSONValue]) {
    guard let key = members["key"]?.stringValue else { return nil }
    self.init(
      key: key, label: members["label"]?.stringValue ?? key, type: members["type"]?.stringValue.flatMap(FormFieldType.init(rawValue:)) ?? .text,
      help: members["help"]?.stringValue ?? "", required: members["required"]?.boolValue ?? false, choices: members["choices"].flatMap([String].init(stored:)) ?? [],
      defaultText: members["default"]?.stringValue ?? "")
  }

  var members: [String: JSONValue] {
    var members: [String: JSONValue] = ["key": .string(key), "label": .string(label), "type": .string(type.rawValue)]
    if !help.isEmpty { members["help"] = .string(help) }
    if isRequired { members["required"] = .bool(true) }
    if !choices.isEmpty { members["choices"] = choices.stored }
    if !defaultText.isEmpty { members["default"] = .string(defaultText) }
    return members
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
public struct TemplateCondition: OpenObject {
  public var key: String
  public var comparison: ConditionOperator
  public var value: String
  var rest = StoredRest()

  public init(key: String, _ comparison: ConditionOperator, _ value: String = "") {
    self.key = key
    self.comparison = comparison
    self.value = value
  }

  init?(members: [String: JSONValue]) {
    guard let key = members["key"]?.stringValue, let comparison = members["is"]?.stringValue.flatMap(ConditionOperator.init(rawValue:)) else { return nil }
    self.init(key: key, comparison, members["value"]?.stringValue ?? "")
  }

  var members: [String: JSONValue] { ["key": .string(key), "is": .string(comparison.rawValue), "value": .string(value)] }
}

public enum RecurrenceFrequency: String, CaseIterable, Hashable, Sendable {
  case daily
  case weekly
  case monthly
  case yearly
}

/// The days a template makes a page on by itself. Each page's id derives from the template and the day, so two devices never make it twice.
public struct RecurrenceRule: OpenObject {
  public static let intervals = 1...366

  /// Daily for one this build does not know, which `unknownFrequency` names and which stays until another is set. Such a rule is due on no day here.
  public var frequency: RecurrenceFrequency
  public var interval: Int
  /// ISO weekdays, 1 for Monday, for a weekly rule; empty takes the first day's.
  public var weekdays: [Int]
  public var start: CivilDate
  public var end: CivilDate?
  public var isPaused: Bool
  var rest = StoredRest()

  public var unknownFrequency: String? { unread("frequency")?.stringValue }

  /// Takes the place of whatever is there, also when this build reads that as the very same. The number and the days of one kind mean something else for another, so
  /// they begin anew.
  public mutating func setFrequency(_ frequency: RecurrenceFrequency) {
    settle("frequency")
    settle("interval")
    settle("weekdays")
    self.frequency = frequency
    interval = 1
    weekdays = []
  }

  public init(_ frequency: RecurrenceFrequency, every interval: Int = 1, weekdays: [Int] = [], start: CivilDate, end: CivilDate? = nil, isPaused: Bool = false) {
    self.frequency = frequency
    self.interval = min(max(interval, Self.intervals.lowerBound), Self.intervals.upperBound)
    self.weekdays = Set(weekdays.filter { (1...7).contains($0) }).sorted()
    self.start = start
    self.end = end
    self.isPaused = isPaused
  }

  init?(members: [String: JSONValue]) {
    guard let frequency = members["frequency"]?.stringValue, let start = members["start"].flatMap(CivilDate.init(stored:)) else { return nil }
    self.init(
      RecurrenceFrequency(rawValue: frequency) ?? .daily, every: members["interval"].flatMap(Int.init(stored:)) ?? 1,
      weekdays: members["weekdays"].flatMap([Int].init(stored:)) ?? [], start: start, end: members["end"].flatMap(CivilDate.init(stored:)),
      isPaused: members["paused"]?.boolValue ?? false)
  }

  var members: [String: JSONValue] {
    var members: [String: JSONValue] = ["frequency": .string(frequency.rawValue), "interval": interval.stored, "start": start.stored]
    if !weekdays.isEmpty { members["weekdays"] = weekdays.stored }
    members["end"] = end?.stored
    if isPaused { members["paused"] = .bool(true) }
    return members
  }
}
