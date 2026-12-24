import FolioCore
import ShadowDesignSystem
import SwiftUI

/// The questions of a template with an input that fits each one.
struct AnswerFields: View {
  let form: [FormField]
  @Binding var draft: AnswerDraft
  let context: TemplateContext
  var focus: FocusState<String?>.Binding

  var body: some View {
    let completed = TemplateForm.completed(draft.given, for: form, in: context)
    let problems = TemplateForm.problems(with: draft.given, for: form, in: context)
    VStack(alignment: .leading, spacing: Spacing.space4) {
      ForEach(form) { field in
        AnswerField(field: field, draft: $draft, completed: completed, problem: draft.problem(with: field, among: problems), today: context.day, focus: focus).id(field.key)
      }
    }
  }
}

private struct AnswerField: View {
  let field: FormField
  @Binding var draft: AnswerDraft
  let completed: FormAnswers
  let problem: FolioError.Code?
  let today: CivilDate
  var focus: FocusState<String?>.Binding

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      if field.type != .toggle { heading }
      input
      if !isLine, let problemText { ShadowValidationMessage(problemText, identifier: TemplatesAccessibilityID.answerProblem(field.key)) }
      if !field.help.isEmpty {
        Text(verbatim: field.help).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).accessibilityHidden(true)
      }
      if field.unknownType != nil { NewerNote(consequence: Text("Until then it is answered with text here.", tableName: "Templates")) }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// A field of one line draws its problem itself, with its frame.
  private var isLine: Bool { field.type == .text || field.type == .number }
  private var problemText: Text? { problem.map { Text(verbatim: TemplateErrors.words($0)) } }
  private var name: String { field.label.isEmpty ? VariableText.words(field.key) : field.label }

  /// Hidden from VoiceOver, which reads the same words as the label of the input.
  private var heading: some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.space2) {
      Text(verbatim: name).shadowFont(.subheadline).foregroundStyle(ShadowColor.textPrimary)
      if field.isRequired { Text("Required", tableName: "Templates").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary) }
    }
    .accessibilityHidden(true)
  }

  private var hint: Text {
    guard field.isRequired, field.type != .toggle else { return Text(verbatim: field.help) }
    return field.help.isEmpty ? Text("Required", tableName: "Templates") : Text("Required. \(field.help)", tableName: "Templates")
  }

  @ViewBuilder
  private var input: some View {
    switch field.type {
    case .text, .number: line
    case .longText:
      ShadowTextEditor(
        text: text, placeholder: Text(verbatim: ""), label: Text(verbatim: name), identifier: TemplatesAccessibilityID.answer(field.key), minHeight: Spacing.space10 * 2
      ) { _ in
        Text(verbatim: "")
      }
      .focused(focus, equals: field.key)
      .accessibilityHint(hint)
    case .date: AnswerDateField(name: name, value: date, today: today, isInvalid: problem != nil, identifier: TemplatesAccessibilityID.answer(field.key)).accessibilityHint(hint)
    case .choice: choice
    case .toggle:
      Toggle(isOn: Binding(get: { draft.flag(of: field, completed) }, set: { draft.given[field.key] = .flag($0) })) { Text(verbatim: name) }
        .accessibilityHint(hint)
        .accessibilityIdentifier(TemplatesAccessibilityID.answer(field.key))
    }
  }

  private var line: some View {
    TextField(text: text, prompt: nil) { Text(verbatim: name) }
      .labelsHidden()
      .focused(focus, equals: field.key)
      #if os(iOS)
        .keyboardType(field.type == .number ? .numbersAndPunctuation : .default)
      #endif
      .shadowField(isFocused: focus.wrappedValue == field.key, identifier: TemplatesAccessibilityID.answer(field.key))
      .shadowValidation(problemText, identifier: TemplatesAccessibilityID.answerProblem(field.key))
      .accessibilityHint(hint)
  }

  private var choice: some View {
    Picker(selection: text) {
      if !field.isRequired || draft.text(of: field, completed).isEmpty { Text("No answer", tableName: "Templates").tag("") }
      ForEach(field.choices, id: \.self) { choice in Text(verbatim: choice).tag(choice) }
    } label: {
      Text(verbatim: name)
    }
    .pickerStyle(.menu)
    .labelsHidden()
    .accessibilityHint(hint)
    .accessibilityIdentifier(TemplatesAccessibilityID.answer(field.key))
  }

  private var text: Binding<String> {
    Binding(get: { draft.text(of: field, completed) }, set: { draft.given[field.key] = .text($0) })
  }

  private var date: Binding<DateValue?> {
    Binding(get: { draft.date(of: field, completed) }, set: { draft.given[field.key] = $0.map { .date($0) } ?? .text("") })
  }
}

/// A date as a button that opens its editor, since a date can also be left out.
struct AnswerDateField: View {
  let name: String
  @Binding var value: DateValue?
  let today: CivilDate
  var isInvalid = false
  let identifier: String
  @State private var isEditing = false

  var body: some View {
    Button {
      isEditing = true
    } label: {
      HStack(spacing: Spacing.space2) {
        Image(systemName: "calendar").foregroundStyle(ShadowColor.textSecondary)
        if let value {
          Text(verbatim: DateText.string(value, today: today)).foregroundStyle(ShadowColor.textPrimary)
        } else {
          Text("Choose a date", tableName: "Templates").foregroundStyle(ShadowColor.textPlaceholder)
        }
        Spacer(minLength: 0)
      }
      .shadowFont(.body)
      .padding(.horizontal, Spacing.space3)
      .frame(minHeight: ShadowDensity.current == .touch ? ShadowMetrics.controlTouchMd : ShadowMetrics.controlMacMd)
      .overlay { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).strokeBorder(isInvalid ? ShadowColor.dangerBorder : ShadowColor.borderControl) }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(verbatim: name))
    .accessibilityValue(value.map { Text(verbatim: DateText.string($0, today: today)) } ?? Text("Not set", tableName: "Templates"))
    .accessibilityIdentifier(identifier)
    .popover(isPresented: $isEditing) {
      DateValueEditor(value: $value, today: today, allowsEnd: false)
        .padding(Spacing.space4)
        .frame(minWidth: 280)
        .presentationCompactAdaptation(.popover)
    }
  }
}
