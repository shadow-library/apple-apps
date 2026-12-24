import FolioCore
import Foundation

/// Answers for the questions of a template that have no default, so that it can be shown before anybody has answered. They read like answers.
nonisolated enum SampleAnswers {
  static func make(for form: [FormField], named name: String, in context: TemplateContext) -> FormAnswers {
    let defaults = TemplateForm.defaults(of: form, in: context)
    var answers = FormAnswers()
    for field in form where defaults[field.key] == nil { answers[field.key] = sample(field, name, context) }
    return answers
  }

  /// Keeps the answers the owner tried out, except those a changed question cannot have any more.
  static func refreshing(_ given: FormAnswers, for form: [FormField], named name: String, in context: TemplateContext) -> FormAnswers {
    let unfit = Set(TemplateForm.problems(with: given, for: form, in: context).filter { $0.reason != .answerRequired }.map(\.key))
    let samples = make(for: form, named: name, in: context)
    var answers = FormAnswers()
    for field in form { answers[field.key] = unfit.contains(field.key) ? samples[field.key] : given[field.key] ?? samples[field.key] }
    return answers
  }

  private static func sample(_ field: FormField, _ name: String, _ context: TemplateContext) -> FormAnswer? {
    switch field.type {
    case .text, .longText: FormKey.normalized(field.key) == FormKey.title ? .text(name) : .text(VariableText.words(field.key))
    case .number: .number(3)
    case .date: .date(DateValue(context.day))
    case .choice: field.choices.first.map { .text($0) }
    case .toggle: .flag(false)
    }
  }
}

nonisolated extension FormAnswers {
  /// What a text field shows of an answer.
  func text(of key: String, locale: Locale = .autoupdatingCurrent) -> String {
    switch self[key] {
    case .text(let text): text
    case .number(let number): number.formatted(.number.grouping(.never).precision(.fractionLength(0...10)).locale(locale))
    case .date(let date): date.text
    case .flag(let isOn): isOn ? "true" : "false"
    case nil: ""
    }
  }

  func date(of key: String) -> DateValue? {
    switch self[key] {
    case .date(let date): date
    case .text(let text): DateValue(text)
    default: nil
    }
  }

  func flag(of key: String) -> Bool {
    switch self[key] {
    case .flag(let isOn): isOn
    case .text(let text): ConditionTest.flag(text) ?? false
    default: false
    }
  }
}
