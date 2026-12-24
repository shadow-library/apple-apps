import FolioCore
import Foundation

/// A question while it is being written. Its variable's name follows the label until the owner names it, and choices keep their identity while they are typed.
nonisolated struct QuestionDraft: Equatable, Identifiable {
  struct Choice: Equatable, Identifiable {
    let id: UUID
    var text: String

    init(_ text: String = "", id: UUID = UUID()) {
      self.id = id
      self.text = text
    }
  }

  let id: UUID
  /// The question it changes; nil for a new one.
  let original: FormField?
  var label: String { didSet { followLabel() } }
  var key: String
  var type: FormFieldType {
    didSet {
      isNewer = false
      fitDefault(from: oldValue)
    }
  }
  /// Whether the kind of answer is one that only a newer version knows. It stays, with everything that belongs to it, until another kind is chosen.
  private(set) var isNewer: Bool
  var help: String
  var isRequired: Bool
  var choices: [Choice]
  var defaultText: String
  /// Names of the other questions.
  let taken: [String]
  private var namesItself: Bool

  init(_ field: FormField? = nil, besides others: [FormField] = [], id: UUID = UUID()) {
    self.id = id
    original = field
    label = field?.label ?? ""
    key = field?.key ?? ""
    type = field?.type ?? .text
    isNewer = field?.unknownType != nil
    help = field?.help ?? ""
    isRequired = field?.isRequired ?? false
    choices = (field?.choices ?? []).map { Choice($0) }
    defaultText = field?.defaultText ?? ""
    taken = others.map(\.key)
    namesItself = field == nil
  }

  /// A question for a name that the content uses and nothing answers.
  init(answering name: String, besides others: [FormField]) {
    self.init(nil, besides: others)
    label = VariableText.words(name)
    key = name
    namesItself = false
  }

  mutating func rename(_ key: String) {
    self.key = key
    namesItself = false
  }

  var isNew: Bool { original == nil }
  var hasChoices: Bool { choices.contains { !$0.text.allSatisfy(\.isWhitespace) } }

  /// Adds an empty choice after another, or at the end, and gives its identity to write in it.
  mutating func addChoice(after id: UUID?) -> UUID {
    let choice = Choice()
    let index = id.flatMap { id in choices.firstIndex { $0.id == id } }.map { $0 + 1 } ?? choices.count
    choices.insert(choice, at: index)
    return choice.id
  }

  mutating func removeChoice(_ id: UUID) {
    let removed = choices.first { $0.id == id }?.text
    choices.removeAll { $0.id == id }
    if let removed, defaultText == removed { defaultText = "" }
  }

  var isRenamed: Bool { original.map { FormKey.normalized($0.key) != FormKey.normalized(key) } ?? false }

  var field: FormField {
    // Begins with the stored one, which can hold parts that only a newer version knows.
    var field = original ?? FormField(key: key, label: label)
    field.key = key
    field.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
    field.help = help.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !isNewer else { return field }
    field.setType(type)
    field.isRequired = isRequired && type != .toggle
    field.choices = type == .choice ? choices.map { $0.text.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } : []
    field.defaultText = defaultText.trimmingCharacters(in: .whitespacesAndNewlines)
    return field
  }

  /// What is wrong with it as it stands, the default included. A label that is still empty is no mistake yet.
  func problems(after earlier: [FormField], in context: TemplateContext) -> [FolioError.Code] {
    var field = field
    field.isRequired = false
    var reasons = key.isEmpty ? [] : TemplateForm.problems(in: [field]).map(\.reason)
    if taken.map(FormKey.normalized).contains(FormKey.normalized(key)) { reasons.append(.formKeyTaken) }
    guard reasons.isEmpty else { return reasons }
    let answers = SampleAnswers.make(for: earlier, named: "", in: context)
    reasons += TemplateForm.problems(with: answers, for: earlier + [field], in: context).filter { $0.index == earlier.count }.map(\.reason)
    return reasons
  }

  var canSave: Bool { !key.isEmpty && !label.allSatisfy(\.isWhitespace) }

  private mutating func followLabel() {
    if namesItself { key = label.allSatisfy(\.isWhitespace) ? "" : FormKey.suggested(for: label, besides: taken) }
  }

  /// A default that says nothing for the new type would only be an error to clear.
  private mutating func fitDefault(from old: FormFieldType) {
    guard type != old else { return }
    if type == .toggle || old == .toggle { defaultText = "" }
    if type == .choice, choices.isEmpty { choices = [Choice(), Choice()] }
    if type == .choice, !choices.map(\.text).contains(defaultText) { defaultText = "" }
    if type == .number, DecimalText.number(defaultText) == nil, !defaultText.contains("{{") { defaultText = "" }
    if type == .date, DateValue(defaultText) == nil, !defaultText.contains("{{") { defaultText = "" }
  }
}

nonisolated extension [FormField] {
  func ordered(by keys: [String]) -> [FormField] { keys.compactMap { key in first { $0.key == key } } }

  /// The form with a question in the place of the one it changes, or at the end.
  func setting(_ field: FormField, over key: String?) -> [FormField] {
    guard let key, let index = firstIndex(where: { $0.key == key }) else { return self + [field] }
    var form = self
    form[index] = field
    return form
  }
}
