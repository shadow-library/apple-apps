import Foundation

/// What a template's texts and conditions ask for, compared with its form, for warnings beside the template's editor.
public struct TemplateInspection: Sendable, Equatable {
  /// Every name used in a variable, in the order they are met.
  public let variables: [String]
  /// Names that are neither a question nor built in; `{{name}}` stays in the page as it was typed.
  public let withoutQuestion: [String]
  /// Variables with a known name that cannot be filled in, because of a filter or an argument that is not known, as they were typed.
  public let unreadable: [String]
  /// Questions whose answer is used nowhere. Empty with a condition only a newer build can read, which may use any of them.
  public let unusedQuestions: [String]
  /// Names a section's condition uses that are neither a question nor built in; they count as not answered.
  public let unknownConditions: [String]
  /// Sections without a condition, which always stay.
  public let sectionsWithoutCondition: [BlockID]
  /// Sections whose condition only a newer build can read. They always stay here too, and there is nothing to mend in them.
  public let sectionsWithUnknownCondition: [BlockID]

  public var isClean: Bool { withoutQuestion.isEmpty && unreadable.isEmpty && unusedQuestions.isEmpty && unknownConditions.isEmpty && sectionsWithoutCondition.isEmpty }
}

public enum TemplateInspector {
  public static func inspect(_ content: TemplateContent) -> TemplateInspection {
    let form = content.template.form
    let questions = form.map { FormKey.normalized($0.key) }
    let known = TemplateResolver.builtInNames.union(questions)
    let samples = Samples(form)
    var variables = [String]()
    var unreadable = [String]()
    let filler = TemplateFiller(language: .english) { body in
      guard let variable = TemplateVariable(body) else { return nil }
      variables.append(variable.name)
      if known.contains(variable.name), !samples.canFill(body) { unreadable.append("{{\(body)}}") }
      return nil
    }
    var conditions = [String]()
    var bare = [BlockID]()
    var unknown = [BlockID]()
    for page in content.ownPages.compactMap({ content.bundle.pages[$0] }) {
      _ = filler.fill(page.page.title)
      _ = filler.fill(page.page.summary)
      for id in page.blocks.ordered {
        guard let block = page.blocks[id] else { continue }
        guard block.type == .conditional else {
          _ = filler.fill(block)
          continue
        }
        if let key = block.attributes.condition?.key {
          conditions.append(FormKey.normalized(key))
        } else if block.attributes.holdsUnknownCondition {
          unknown.append(id)
        } else {
          bare.append(id)
        }
      }
      for cell in page.cells.sorted(by: { $0.key < $1.key }) { _ = filler.fill(cell.value, of: nil, options: []) }
    }
    let used = Set(variables + conditions + form.flatMap { TemplateEngine.names(in: $0.defaultText) } + [FormKey.title])
    return TemplateInspection(
      variables: unique(variables), withoutQuestion: unique(variables.filter { !known.contains($0) }), unreadable: unique(unreadable),
      unusedQuestions: unknown.isEmpty ? questions.filter { !used.contains($0) } : [], unknownConditions: unique(conditions.filter { !known.contains($0) }),
      sectionsWithoutCondition: bare, sectionsWithUnknownCondition: unknown)
  }

  /// One answer of each question's type, to see whether a variable's filters and argument fit it.
  private struct Samples {
    private let resolver: TemplateResolver

    init(_ form: [FormField]) {
      var answers = FormAnswers()
      for field in form { answers[field.key] = field.type.sample }
      var context = TemplateContext(day: CivilDate(dayNumber: 0), minute: 0, madeAt: 0, language: .english)
      context.parentTitle = "Page"
      resolver = TemplateResolver(form: form, answers: answers, context: context, title: "Page")
    }

    func canFill(_ body: String) -> Bool { resolver.value(of: body) != nil }
  }

  private static func unique(_ names: [String]) -> [String] {
    var seen = Set<String>()
    return names.filter { seen.insert($0).inserted }
  }
}

extension FormFieldType {
  fileprivate var sample: FormAnswer {
    switch self {
    case .text, .longText, .choice: .text("text")
    case .number: .number(1)
    case .date: .date(DateValue(CivilDate(dayNumber: 0)))
    case .toggle: .flag(true)
    }
  }
}
