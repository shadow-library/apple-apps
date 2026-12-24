import FolioCore
import Foundation

/// What a condition is about, which decides how it can be tested.
nonisolated enum ConditionSubject: Hashable {
  case question(FormField)
  /// The day of the week the page is made on.
  case weekday
  /// The title of what the page is made in.
  case parent
  case title
  /// A name nobody answers any more, or a variable the list does not offer.
  case other(String)

  init(key: String, fields: [FormField]) {
    let key = FormKey.normalized(key)
    if let field = fields.first(where: { FormKey.normalized($0.key) == key }) {
      self = .question(field)
      return
    }
    switch key {
    case "weekday": self = .weekday
    case "parent": self = .parent
    case FormKey.title: self = .title
    default: self = .other(key)
    }
  }

  var key: String {
    switch self {
    case .question(let field): field.key
    case .weekday: "weekday"
    case .parent: "parent"
    case .title: FormKey.title
    case .other(let key): key
    }
  }

  var tests: [ConditionTest] {
    switch self {
    case .question(let field):
      switch field.type {
      case .text, .longText: [.equals, .notEquals, .contains, .isAnswered, .isNotAnswered]
      case .number, .date, .choice: [.equals, .notEquals, .isAnswered, .isNotAnswered]
      case .toggle: [.isOn, .isOff]
      }
    case .weekday: [.equals, .notEquals]
    case .parent, .title: [.equals, .notEquals, .contains, .isAnswered, .isNotAnswered]
    case .other: [.equals, .notEquals, .contains, .isAnswered, .isNotAnswered]
    }
  }

  /// The first answer of a question that offers a few, so that a test never starts with nothing to compare with.
  var startingValue: String { if case .question(let field) = self, field.type == .choice { field.choices.first ?? "" } else { "" } }

  /// What a condition starts with when it turns to this.
  func start(weekday: String) -> TemplateCondition {
    switch self {
    case .question(let field):
      switch field.type {
      case .toggle: ConditionTest.isOn.condition(on: field.key, value: "")
      case .choice: TemplateCondition(key: field.key, .equals, startingValue)
      default: TemplateCondition(key: field.key, .isAnswered)
      }
    case .weekday: TemplateCondition(key: key, .equals, weekday)
    case .parent, .title, .other: TemplateCondition(key: key, .contains)
    }
  }
}

/// How a condition is put to the owner. A yes-or-no question is on or off, which is stored as being equal to true or false.
nonisolated enum ConditionTest: Hashable, CaseIterable {
  case equals, notEquals, contains, isAnswered, isNotAnswered, isOn, isOff

  init(_ condition: TemplateCondition, about subject: ConditionSubject) {
    if case .question(let field) = subject, field.type == .toggle {
      let isOn = Self.flag(condition.value) ?? false
      switch condition.comparison {
      case .equals, .contains: self = isOn ? .isOn : .isOff
      case .notEquals: self = isOn ? .isOff : .isOn
      case .isAnswered: self = .isOn
      case .isNotAnswered: self = .isOff
      }
      return
    }
    switch condition.comparison {
    case .equals: self = .equals
    case .notEquals: self = .notEquals
    case .contains: self = .contains
    case .isAnswered: self = .isAnswered
    case .isNotAnswered: self = .isNotAnswered
    }
  }

  var key: String {
    switch self {
    case .equals: "equals"
    case .notEquals: "not-equals"
    case .contains: "contains"
    case .isAnswered: "is-answered"
    case .isNotAnswered: "is-not-answered"
    case .isOn: "is-on"
    case .isOff: "is-off"
    }
  }

  var needsValue: Bool { self == .equals || self == .notEquals || self == .contains }

  func condition(on key: String, value: String) -> TemplateCondition {
    switch self {
    case .equals: TemplateCondition(key: key, .equals, value)
    case .notEquals: TemplateCondition(key: key, .notEquals, value)
    case .contains: TemplateCondition(key: key, .contains, value)
    case .isAnswered: TemplateCondition(key: key, .isAnswered)
    case .isNotAnswered: TemplateCondition(key: key, .isNotAnswered)
    case .isOn: TemplateCondition(key: key, .equals, "true")
    case .isOff: TemplateCondition(key: key, .equals, "false")
    }
  }

  static func flag(_ text: String) -> Bool? {
    switch text.lowercased() {
    case "true", "yes", "on", "1": true
    case "false", "no", "off", "0", "": false
    default: nil
    }
  }

  var title: String {
    switch self {
    case .equals: String(localized: "is", table: "Templates")
    case .notEquals: String(localized: "is not", table: "Templates")
    case .contains: String(localized: "contains", table: "Templates")
    case .isAnswered: String(localized: "is answered", table: "Templates")
    case .isNotAnswered: String(localized: "is not answered", table: "Templates")
    case .isOn: String(localized: "is on", table: "Templates")
    case .isOff: String(localized: "is off", table: "Templates")
    }
  }
}

nonisolated enum ConditionWords {
  /// A condition as a sentence, for lists and VoiceOver. Nil always stays.
  static func sentence(_ condition: TemplateCondition?, fields: [FormField], today: CivilDate) -> String {
    guard let condition else { return String(localized: "Always shown", table: "Templates") }
    let subject = ConditionSubject(key: condition.key, fields: fields)
    let test = ConditionTest(condition, about: subject)
    let name = name(of: subject)
    guard test.needsValue else { return String(localized: "Shown when \(name) \(test.title)", table: "Templates") }
    let value = value(condition.value, of: subject, today: today)
    return String(localized: "Shown when \(name) \(test.title) “\(value)”", table: "Templates")
  }

  static func name(of subject: ConditionSubject) -> String {
    switch subject {
    case .question(let field): field.label.isEmpty ? VariableText.words(field.key) : field.label
    case .weekday: String(localized: "Day of the week", table: "Templates")
    case .parent: String(localized: "Title of the page it’s in", table: "Templates")
    case .title: String(localized: "Page title", table: "Templates")
    case .other(let key): VariableText.variable(key)
    }
  }

  static func value(_ value: String, of subject: ConditionSubject, today: CivilDate) -> String {
    switch subject {
    case .weekday: weekday(of: value).map { TemplateLanguage.device.weekdays[$0] } ?? value
    case .question(let field) where field.type == .number: ConditionNumber.shown(value)
    case .question(let field) where field.type == .date: DateValue(value).map { DateText.string($0, today: today) } ?? value
    default: value
    }
  }

  /// Names of days are stored in English and shown in the owner's language, so that a template means the same on every device.
  static func weekday(of stored: String) -> Int? { TemplateLanguage.english.weekdays.firstIndex { $0.caseInsensitiveCompare(stored) == .orderedSame } }

  /// Whether a test has nothing to compare with yet, which would hold for every answer or for none.
  static func isUnfinished(_ condition: TemplateCondition, fields: [FormField]) -> Bool {
    ConditionTest(condition, about: ConditionSubject(key: condition.key, fields: fields)).needsValue && condition.value.allSatisfy(\.isWhitespace)
  }
}

/// A number typed the owner's way is stored with a point, which is what every device reads.
nonisolated enum ConditionNumber {
  static func shown(_ stored: String, separator: String = Locale.autoupdatingCurrent.decimalSeparator ?? ".") -> String { stored.replacing(".", with: separator) }
  static func stored(_ typed: String, separator: String = Locale.autoupdatingCurrent.decimalSeparator ?? ".") -> String { typed.replacing(separator, with: ".") }
}
