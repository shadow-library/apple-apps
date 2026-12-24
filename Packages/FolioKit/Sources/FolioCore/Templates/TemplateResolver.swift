import Foundation

/// The day, place and language a template is filled in for.
public struct TemplateContext: Sendable, Equatable {
  /// What `{{today}}` is: the day of the edit, or the day a repeating template is due.
  public var day: CivilDate
  /// Minutes since midnight. A page a rule makes has none, since two devices make it at different times and have to make the same page.
  public var minute: Int?
  /// When the pages count as created, in milliseconds.
  public var madeAt: Int64
  public var language: TemplateLanguage
  /// The title of the page, folder or database the result goes into; empty at the top of the workspace.
  public var parentTitle: String
  /// The title of the page that blocks are put into; nil when a page of its own is made, whose title the template gives.
  public var pageTitle: String?

  public init(day: CivilDate, minute: Int?, madeAt: Int64, language: TemplateLanguage, parentTitle: String = "", pageTitle: String? = nil) {
    self.day = day
    self.minute = minute
    self.madeAt = madeAt
    self.language = language
    self.parentTitle = parentTitle
    self.pageTitle = pageTitle
  }

  public init(at moment: EditMoment, language: TemplateLanguage, parentTitle: String = "", pageTitle: String? = nil) {
    self.init(day: moment.today, minute: moment.minute, madeAt: moment.millis, language: language, parentTitle: parentTitle, pageTitle: pageTitle)
  }
}

/// What each variable and condition of a template means for one set of answers. A question of the form wins over a built-in name, so a name a later version adds
/// never changes a template that has a question of that name.
struct TemplateResolver: Sendable {
  let context: TemplateContext
  /// What `{{title}}` gives when no question is named so.
  var title: String
  private let questions: Set<String>
  private let answers: FormAnswers

  static let builtInNames = FormKey.reserved.union([FormKey.title])

  init(form: [FormField], answers: FormAnswers, context: TemplateContext, title: String = "") {
    self.context = context
    self.title = title
    self.answers = answers
    questions = Set(form.map { FormKey.normalized($0.key) })
  }

  /// Nil for what is no variable, which stays as it was typed.
  func value(of body: String) -> TemplateValue? {
    guard let variable = TemplateVariable(body), var value = value(named: variable.name, argument: variable.argument) else { return nil }
    for filter in variable.filters {
      guard let next = value.applying(filter, in: context.language) else { return nil }
      value = next
    }
    return value
  }

  /// A question's default: a date or a number when the text is one variable that gives one.
  func answer(for text: String) -> FormAnswer? {
    guard !text.isEmpty else { return nil }
    let filler = TemplateFiller(language: context.language, value: value(of:))
    guard let sole = filler.soleValue(of: text) else { return .text(filler.fill(text)) }
    switch sole {
    case .empty: return nil
    case .number(let number): return .number(number)
    case .flag(let isOn): return .flag(isOn)
    case .date(let date, nil): return .date(date)
    case .text, .date: return .text(sole.text(in: context.language))
    }
  }

  /// A section whose condition is not set, or was set by a newer version, stays: nothing goes without a reason that can be read.
  func holds(_ condition: TemplateCondition?) -> Bool {
    guard let condition else { return true }
    let value = value(named: FormKey.normalized(condition.key), argument: nil) ?? .empty
    return switch condition.comparison {
    case .isAnswered: !value.isBlank
    case .isNotAnswered: value.isBlank
    case .equals: equals(value, condition.value)
    case .notEquals: !equals(value, condition.value)
    case .contains: condition.value.isEmpty || value.text(in: context.language).range(of: condition.value, options: .caseInsensitive) != nil
    }
  }

  private func equals(_ value: TemplateValue, _ text: String) -> Bool {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if case .number(let number) = value, let other = DecimalText.number(text) { return number == other }
    if case .flag(let isOn) = value, let other = FormField.flag(text) { return isOn == other }
    if case .date(let date, _) = value, let other = DateValue(text) { return date == other || (other.startMinute == nil && other.end == nil && date.start == other.start) }
    if value.reads(text, in: context.language) { return true }
    // Names of days and months are stored in English, so that a template means the same on a device set to another language.
    if case .date(_, _?) = value { return value.reads(text, in: .english) }
    return false
  }

  private func value(named name: String, argument: String?) -> TemplateValue? {
    guard let base = answered(name) ?? builtIn(name) else { return nil }
    guard let argument else { return base }
    guard let offset = DateOffset(argument) else { return nil }
    switch base {
    case .date(let date, let pattern): return .date(offset.applied(to: date), pattern)
    case .empty: return .empty
    case .text, .number, .flag: return nil
    }
  }

  private func answered(_ name: String) -> TemplateValue? {
    if let answer = answers[name] { return answer.value }
    return questions.contains(name) ? .empty : nil
  }

  private func builtIn(_ name: String) -> TemplateValue? {
    let day = DateValue(context.day)
    let now = DateValue(context.day, minute: context.minute)
    switch name {
    case "today", "date": return .date(day, nil)
    case "now": return .date(now, nil)
    case "time": return context.minute == nil ? .empty : .date(now, context.language.time)
    case "weekday": return .date(day, Self.weekday)
    case "week": return .date(day, Self.week)
    case "month": return .date(day, Self.month)
    case "year": return .date(day, Self.year)
    case FormKey.title: return title.isEmpty ? .empty : .text(title)
    case "parent": return context.parentTitle.isEmpty ? .empty : .text(context.parentTitle)
    default: return nil
    }
  }

  private static let weekday = DatePattern(parts: [.field("E", 4)])
  private static let week = DatePattern(parts: [.field("w", 1)])
  private static let month = DatePattern(parts: [.field("L", 4)])
  private static let year = DatePattern(parts: [.field("y", 4)])
}

extension TemplateValue {
  fileprivate func reads(_ text: String, in language: TemplateLanguage) -> Bool {
    self.text(in: language).trimmingCharacters(in: .whitespacesAndNewlines).compare(text, options: .caseInsensitive) == .orderedSame
  }
}

/// `+7d`, `-1m`, `+1y-1d`: days, weeks, months and years, applied in the order they are written.
struct DateOffset: Sendable {
  private let steps: [(count: Int, unit: Character)]

  init?(_ text: String) {
    let text = text.filter { !$0.isWhitespace }
    guard text.wholeMatch(of: /([+-]?[0-9]{1,5}[dwmyDWMY])+/) != nil else { return nil }
    steps = text.lowercased().matches(of: /([+-]?[0-9]{1,5})([dwmy])/).compactMap { match in Int(match.output.1).flatMap { count in match.output.2.first.map { (count, $0) } } }
  }

  func applied(to date: DateValue) -> DateValue {
    DateValue(applied(to: date.start), minute: date.startMinute, end: date.end.map(applied(to:)), endMinute: date.endMinute)
  }

  private func applied(to day: CivilDate) -> CivilDate {
    steps.reduce(day) { day, step in
      switch step.unit {
      case "d": day.adding(days: step.count)
      case "w": day.adding(days: step.count * 7)
      case "m": day.adding(months: step.count)
      default: day.adding(months: step.count * 12)
      }
    }
  }
}
