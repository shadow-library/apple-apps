import FolioCore
import Foundation

/// The variables a template can use, with what each gives on the day it is looked at.
nonisolated struct VariableReference: Identifiable, Equatable {
  struct Group: Identifiable, Equatable {
    let title: String
    let variables: [VariableReference]

    var id: String { title }
  }

  /// As it is written in the content.
  let text: String
  let meaning: String
  /// What it becomes now; empty when it has nothing to show, such as the time in a page made for a whole day.
  let example: String

  var id: String { text }

  static func groups(for form: [FormField], in context: TemplateContext) -> [Group] {
    let answers = SampleAnswers.make(for: form, named: "", in: context)
    let questions = form.map { field in
      VariableReference(
        text: VariableText.variable(field.key), meaning: field.label.isEmpty ? VariableText.words(field.key) : field.label,
        example: example(VariableText.variable(field.key), form, answers, context))
    }
    let groups = [
      Group(title: String(localized: "Questions", table: "Templates"), variables: questions),
      Group(title: String(localized: "Day and time", table: "Templates"), variables: days.map { entry($0, form, answers, context) }),
      Group(title: String(localized: "The page", table: "Templates"), variables: page.map { entry($0, form, answers, context) }),
      Group(title: String(localized: "Changing what it writes", table: "Templates"), variables: changes.map { entry($0, form, answers, context) }),
    ]
    return groups.filter { !$0.variables.isEmpty }
  }

  private static var days: [(String, String)] {
    [
      ("{{today}}", String(localized: "The day the page is made", table: "Templates")),
      ("{{today:+7d}}", String(localized: "A week later. Use d, w, m or y with + or -.", table: "Templates")),
      ("{{today|EEEE d MMMM}}", String(localized: "The day, written your way", table: "Templates")),
      ("{{weekday}}", String(localized: "The name of the day", table: "Templates")),
      ("{{week}}", String(localized: "The number of the week", table: "Templates")),
      ("{{month}}", String(localized: "The name of the month", table: "Templates")),
      ("{{year}}", String(localized: "The year", table: "Templates")),
      ("{{time}}", String(localized: "The time the page is made", table: "Templates")),
      ("{{now}}", String(localized: "The day and the time together", table: "Templates")),
    ]
  }

  private static var page: [(String, String)] {
    [
      ("{{title}}", String(localized: "The title of the page", table: "Templates")),
      ("{{parent}}", String(localized: "The title of the page it’s in", table: "Templates")),
    ]
  }

  private static var changes: [(String, String)] {
    [
      ("{{title|upper}}", String(localized: "In capitals. Also lower and trim.", table: "Templates")),
      ("{{parent|default:the workspace}}", String(localized: "Other words when it would be empty", table: "Templates")),
    ]
  }

  private static func entry(_ variable: (String, String), _ form: [FormField], _ answers: FormAnswers, _ context: TemplateContext) -> VariableReference {
    VariableReference(text: variable.0, meaning: variable.1, example: example(variable.0, form, answers, context))
  }

  /// Read as the default of one more question, which is filled in exactly as the content is.
  private static func example(_ text: String, _ form: [FormField], _ answers: FormAnswers, _ context: TemplateContext) -> String {
    let key = FormKey.suggested(for: "example", besides: form.map(\.key))
    let probe = FormField(key: key, label: "", type: .text, help: "", required: false, choices: [], defaultText: text)
    let result = TemplateForm.completed(answers, for: form + [probe], in: context).text(of: key)
    return result == text ? "" : result
  }
}
