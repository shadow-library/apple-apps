import Foundation

public enum FormAnswer: Hashable, Sendable {
  case text(String)
  case number(Decimal)
  case date(DateValue)
  case flag(Bool)
}

/// What the owner answered, by key. An answer that was cleared is an empty text; one that was never given takes the question's default.
public struct FormAnswers: Hashable, Sendable, ExpressibleByDictionaryLiteral {
  private var values: [String: FormAnswer] = [:]

  public init(_ values: [String: FormAnswer] = [:]) {
    for (key, value) in values.sorted(by: { $0.key < $1.key }) { self[key] = value }
  }

  public init(dictionaryLiteral elements: (String, FormAnswer)...) {
    self.init(Dictionary(elements) { $1 })
  }

  public subscript(key: String) -> FormAnswer? {
    get { values[FormKey.normalized(key)] }
    set { values[FormKey.normalized(key)] = newValue }
  }

  public var keys: Set<String> { Set(values.keys) }
}

/// The names questions are known by inside `{{…}}`: letters of any script, digits and underscores, the same in upper and lower case.
public enum FormKey {
  public static let maximumLength = 40
  /// Fills the title of the page that is made.
  public static let title = "title"
  public static let reserved: Set<String> = ["today", "now", "time", "date", "weekday", "week", "month", "year", "parent"]

  public static func normalized(_ key: String) -> String { key.precomposedStringWithCanonicalMapping.lowercased() }

  public static func isWellFormed(_ key: String) -> Bool { !key.isEmpty && key.count <= maximumLength && key.allSatisfy(isAllowed) }

  /// A key made from a question's label that no other question has.
  public static func suggested(for label: String, besides taken: [String] = []) -> String {
    let folded = normalized(label.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil))
    let words = folded.split { !isAllowed($0) || $0 == "_" }.joined(separator: "_").prefix(maximumLength - 4)
    let base = words.isEmpty ? "question" : String(words)
    let taken = Set(taken.map(normalized)).union(reserved)
    if !taken.contains(base) { return base }
    let numbers = (2...(taken.count + 2)).lazy.map { "\(base)_\($0)" }
    return numbers.first { !taken.contains($0) } ?? base
  }

  private static func isAllowed(_ character: Character) -> Bool { character.isLetter || character.isNumber || character == "_" }
}

public struct FormProblem: Hashable, Sendable {
  /// The question's place in the form.
  public let index: Int
  public let key: String
  public let reason: FolioError.Code
}

public enum TemplateForm {
  /// What is wrong with the questions themselves, for the form's editor.
  public static func problems(in form: [FormField]) -> [FormProblem] {
    var seen = Set<String>()
    return form.enumerated().flatMap { index, field in
      var reasons = [FolioError.Code]()
      let key = FormKey.normalized(field.key)
      if !FormKey.isWellFormed(field.key) { reasons.append(.formKeyInvalid) }
      if FormKey.reserved.contains(key) { reasons.append(.formKeyReserved) }
      if !seen.insert(key).inserted { reasons.append(.formKeyTaken) }
      if field.type == .choice {
        if field.choices.allSatisfy({ $0.allSatisfy(\.isWhitespace) }) { reasons.append(.formChoicesMissing) }
        if Set(field.choices).count < field.choices.count { reasons.append(.formChoiceTaken) }
      }
      return reasons.map { FormProblem(index: index, key: field.key, reason: $0) }
    }
  }

  /// The answers a form starts with: every default, with its variables filled in.
  public static func defaults(of form: [FormField], in context: TemplateContext) -> FormAnswers { resolve(form, FormAnswers(), in: context).answers }

  /// Every answer as it stands while a form is being filled in: what was given, and for the rest the defaults, which can use the answers before them.
  public static func completed(_ answers: FormAnswers, for form: [FormField], in context: TemplateContext) -> FormAnswers { resolve(form, answers, in: context).answers }

  /// What keeps a page from being made with these answers.
  public static func problems(with answers: FormAnswers, for form: [FormField], in context: TemplateContext) -> [FormProblem] { resolve(form, answers, in: context).problems }

  /// Every answer as its question's type, the default standing in for one that was not given. A default may use the built-in variables and the questions before it.
  static func resolve(_ form: [FormField], _ answers: FormAnswers, in context: TemplateContext) -> (answers: FormAnswers, problems: [FormProblem]) {
    var resolved = answers
    var problems = [FormProblem]()
    for (index, field) in form.enumerated() {
      let resolver = TemplateResolver(form: Array(form.prefix(index)), answers: resolved, context: context)
      let given = answers[field.key] ?? resolver.answer(for: field.defaultText)
      do throws(FormAnswerRefusal) {
        resolved[field.key] = try field.read(given, in: context.language)
        if field.isRequired, field.type != .toggle, resolved[field.key] == nil { problems.append(FormProblem(index: index, key: field.key, reason: .answerRequired)) }
      } catch {
        problems.append(FormProblem(index: index, key: field.key, reason: error.reason))
      }
    }
    return (resolved, problems)
  }
}

struct FormAnswerRefusal: Error {
  let reason: FolioError.Code
}

extension FormField {
  /// An answer as this question's type; nil when there is none.
  func read(_ answer: FormAnswer?, in language: TemplateLanguage) throws(FormAnswerRefusal) -> FormAnswer? {
    let text = answer?.value.text(in: language) ?? ""
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    switch (type, answer) {
    case (.toggle, .flag), (.number, .number), (.date, .date): return answer
    case (.toggle, _):
      guard let isOn = Self.flag(trimmed) else { throw FormAnswerRefusal(reason: .answerNotChoice) }
      return .flag(isOn)
    case _ where trimmed.isEmpty: return nil
    case (.text, _), (.longText, _): return .text(text)
    case (.number, _):
      guard let number = Self.number(trimmed, decimal: language.decimalSeparator) else { throw FormAnswerRefusal(reason: .answerNotNumber) }
      return .number(number)
    case (.date, _):
      guard let date = DateValue(trimmed) else { throw FormAnswerRefusal(reason: .answerNotDate) }
      return .date(date)
    case (.choice, _):
      guard let choice = choices.first(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed }) else { throw FormAnswerRefusal(reason: .answerNotChoice) }
      return .text(choice)
    }
  }

  /// Where a comma begins the fraction, points between groups of three digits only group them.
  private static func number(_ text: String, decimal: String) -> Decimal? {
    if decimal != ".", text.wholeMatch(of: /[+-]?[1-9][0-9]{0,2}(?:\.[0-9]{3})+(?:[^0-9.][0-9]+)?/) != nil {
      return DecimalText.number(text.replacing(".", with: "").replacing(decimal, with: "."))
    }
    return DecimalText.number(text) ?? DecimalText.number(text.replacing(decimal, with: "."))
  }

  static func flag(_ text: String) -> Bool? {
    switch text.lowercased() {
    case "true", "yes", "on", "1": true
    case "false", "no", "off", "0", "": false
    default: nil
    }
  }
}

extension FormAnswer {
  var value: TemplateValue {
    switch self {
    case .text(let text): text.isEmpty ? .empty : .text(text)
    case .number(let number): .number(number)
    case .date(let date): .date(date, nil)
    case .flag(let isOn): .flag(isOn)
    }
  }
}
