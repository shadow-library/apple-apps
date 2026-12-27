import FolioCore
import ShadowDesignSystem
import SwiftUI

/// Writes one question of a template's form.
struct QuestionSheet: View {
  @State private var draft: QuestionDraft
  @State private var dismissGuard = ShadowDismissGuard()
  @FocusState private var focus: Field?
  @Environment(\.dismiss) private var dismiss
  private let started: QuestionDraft
  private let form: [FormField]
  private let context: TemplateContext
  private let used: [String]
  private let repeats: Bool
  private let onSave: ([FormField]) -> Void
  private let onDelete: (String) -> Void

  private enum Field: Hashable {
    case label, help, key, standard
    case choice(UUID)
  }

  /// - Parameters:
  ///   - used: the names the content uses.
  ///   - repeats: whether the template makes pages by itself, which nobody is there to answer for.
  init(
    draft: QuestionDraft, form: [FormField], used: [String], repeats: Bool, context: TemplateContext, onSave: @escaping ([FormField]) -> Void,
    onDelete: @escaping (String) -> Void
  ) {
    _draft = State(initialValue: draft)
    started = draft
    self.form = form
    self.used = used
    self.repeats = repeats
    self.context = context
    self.onSave = onSave
    self.onDelete = onDelete
  }

  var body: some View {
    let problems = draft.problems(after: earlier, in: context) + (needsDefault ? [.recurrenceNeedsDefaults] : [])
    Form {
      ask
      if draft.type == .choice { choices(problems) }
      if !draft.isNewer { standard(problems) }
      variable(problems)
      if let original = draft.original {
        Section {
          Button(role: .destructive) {
            onDelete(original.key)
            dismiss()
          } label: {
            Text("Delete Question", tableName: "Templates")
          }
          .accessibilityIdentifier(TemplatesAccessibilityID.questionRemove)
        }
      }
    }
    .formStyle(.grouped)
    .scrollContentBackground(.hidden)
    #if os(macOS)
      .frame(minWidth: 460, idealWidth: 500, minHeight: 420, idealHeight: 560)
    #endif
    .shadowSheetHeader(
      draft.isNew ? Text("New Question", tableName: "Templates") : Text("Edit Question", tableName: "Templates"), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Cancel", tableName: "Templates"), identifier: TemplatesAccessibilityID.questionCancel) { if dismissGuard.requestDismiss() { dismiss() } },
      confirm: ShadowSheetConfirm(
        draft.isNew ? Text("Add", tableName: "Templates") : Text("Save", tableName: "Templates"), isDisabled: !draft.canSave || !problems.isEmpty || draft == started,
        submitShortcut: true, identifier: TemplatesAccessibilityID.questionSave
      ) {
        onSave(form.setting(draft.field, over: draft.original?.key))
        dismiss()
      }
    )
    .shadowSheetStyle(.form)
    .shadowDismissGuard(
      $dismissGuard, title: Text("Discard this question?", tableName: "Templates"), discardTitle: Text("Discard", tableName: "Templates"),
      keepEditingTitle: Text("Keep Editing", tableName: "Templates"), discardIdentifier: TemplatesAccessibilityID.questionDiscard,
      keepEditingIdentifier: TemplatesAccessibilityID.questionKeepEditing
    ) {
      dismiss()
    }
    .onChange(of: draft) { _, draft in dismissGuard.hasUnsavedChanges = draft != started }
    .task { if draft.label.isEmpty { focus = .label } }
  }

  /// A default can use only the questions asked before this one.
  private var earlier: [FormField] {
    guard let key = draft.original?.key, let index = form.firstIndex(where: { $0.key == key }) else { return form }
    return Array(form[..<index])
  }

  private var needsDefault: Bool { repeats && draft.canSave && draft.isRequired && draft.type != .toggle && draft.defaultText.allSatisfy(\.isWhitespace) }

  private var ask: some View {
    Section {
      TextField(text: $draft.label, prompt: Text("Who is it with?", tableName: "Templates").shadowPrompt()) { Text("Question", tableName: "Templates") }
        .multilineTextAlignment(.leading)
        .focused($focus, equals: .label)
        .accessibilityIdentifier(TemplatesAccessibilityID.questionLabel)
      Picker(selection: Binding(draft.type, isNewer: draft.isNewer) { draft.type = $0 }) {
        StoredPick<FormFieldType>.line(draft.isNewer)
        ForEach(FormFieldType.allCases, id: \.self) { type in
          Label(title: { Text(verbatim: type.title) }, icon: { Image(systemName: type.systemImage) }).tag(StoredPick.known(type))
        }
      } label: {
        Text("Kind of answer", tableName: "Templates")
      }
      .accessibilityIdentifier(TemplatesAccessibilityID.questionType)
      TextField(text: $draft.help, prompt: Text("Shown under the question", tableName: "Templates").shadowPrompt()) { Text("Note", tableName: "Templates") }
        .multilineTextAlignment(.leading)
        .focused($focus, equals: .help)
        .accessibilityIdentifier(TemplatesAccessibilityID.questionHelp)
      if draft.type != .toggle, !draft.isNewer {
        Toggle(isOn: $draft.isRequired) { Text("Needs an answer", tableName: "Templates") }.accessibilityIdentifier(TemplatesAccessibilityID.questionRequired)
      }
    } footer: {
      if draft.isNewer { NewerNote(consequence: Text("Until then it is answered with text here.", tableName: "Templates")) }
    }
  }

  private func choices(_ problems: [FolioError.Code]) -> some View {
    Section {
      ForEach($draft.choices) { $choice in
        let index = draft.choices.firstIndex { $0.id == choice.id } ?? 0
        HStack(spacing: Spacing.space2) {
          TextField(text: $choice.text, prompt: Text("Choice \(index + 1)", tableName: "Templates").shadowPrompt()) { Text("Choice \(index + 1)", tableName: "Templates") }
            .labelsHidden()
            .focused($focus, equals: .choice(choice.id))
            .onSubmit { addChoice(after: choice.id) }
            .accessibilityIdentifier(TemplatesAccessibilityID.choice(index))
          IconButton(title: Text("Remove Choice \(index + 1)", tableName: "Templates"), systemImage: "minus.circle", identifier: TemplatesAccessibilityID.choiceRemove(index)) {
            draft.removeChoice(choice.id)
          }
          .foregroundStyle(ShadowColor.textSecondary)
        }
        .contextMenu { choiceMoves(choice.id).shadowMenuContent() }
        .accessibilityActions { choiceMoves(choice.id) }
      }
      #if os(iOS)
        .onMove { draft.choices = ListOrder.moving(draft.choices, from: $0, to: $1) }
      #endif
      Button {
        addChoice(after: nil)
      } label: {
        Label(title: { Text("Add Choice", tableName: "Templates") }, icon: { Image(systemName: "plus") })
      }
      .accessibilityIdentifier(TemplatesAccessibilityID.questionAddChoice)
    } header: {
      Text("Choices", tableName: "Templates").setupHeader()
    } footer: {
      if draft.hasChoices { problem(in: problems, among: [.formChoicesMissing, .formChoiceTaken]) }
    }
  }

  @ViewBuilder
  private func choiceMoves(_ id: UUID) -> some View {
    let ids = draft.choices.map(\.id)
    choiceMove(id, .up, in: ids, Text("Move Up", tableName: "Templates")).accessibilityIdentifier(TemplatesAccessibilityID.questionUp)
    choiceMove(id, .down, in: ids, Text("Move Down", tableName: "Templates")).accessibilityIdentifier(TemplatesAccessibilityID.questionDown)
  }

  private func choiceMove(_ id: UUID, _ step: ListOrder.Step, in ids: [UUID], _ title: Text) -> some View {
    Button {
      if let moved = ListOrder.moving(id, step, in: ids) { draft.choices = moved.compactMap { id in draft.choices.first { $0.id == id } } }
    } label: {
      title
    }
    .disabled(!ListOrder.canMove(id, step, in: ids))
  }

  private func addChoice(after id: UUID?) { focus = .choice(draft.addChoice(after: id)) }

  private func standard(_ problems: [FolioError.Code]) -> some View {
    Section {
      switch draft.type {
      case .toggle:
        Toggle(isOn: Binding(get: { ConditionTest.flag(draft.defaultText) ?? false }, set: { draft.defaultText = $0 ? "true" : "" })) {
          Text("On to begin with", tableName: "Templates")
        }
        .accessibilityIdentifier(TemplatesAccessibilityID.questionDefaultFlag)
      case .choice:
        Picker(selection: $draft.defaultText) {
          Text("No answer", tableName: "Templates").tag("")
          ForEach(draft.field.choices, id: \.self) { choice in Text(verbatim: choice).tag(choice) }
        } label: {
          Text("Answer to begin with", tableName: "Templates")
        }
        .accessibilityIdentifier(TemplatesAccessibilityID.questionDefault)
      case .text, .longText, .number, .date: standardText
      }
    } header: {
      Text("Default", tableName: "Templates").setupHeader()
    } footer: {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        problem(in: problems, among: [.answerNotNumber, .answerNotDate, .answerNotChoice, .recurrenceNeedsDefaults])
        if let resolved { ShadowSectionFooter(Text("Now: \(resolved)", tableName: "Templates")) }
      }
    }
  }

  @ViewBuilder
  private var standardField: some View {
    let words = Text("Answer to begin with", tableName: "Templates")
    if draft.type == .date {
      TextField(text: $draft.defaultText, prompt: Text("2026-03-09 or {{today}}", tableName: "Templates").shadowPrompt()) { words }.multilineTextAlignment(.leading)
    } else {
      TextField(words, text: $draft.defaultText, axis: draft.type == .longText ? .vertical : .horizontal, inForm: true)
    }
  }

  private var standardText: some View {
    HStack(spacing: Spacing.space2) {
      standardField
        .focused($focus, equals: .standard)
        .accessibilityIdentifier(TemplatesAccessibilityID.questionDefault)
      Menu {
        ForEach(offers, id: \.self) { text in
          Button {
            draft.defaultText = draft.type == .date || draft.type == .number ? text : draft.defaultText + text
          } label: {
            Text(verbatim: text)
          }
          .accessibilityIdentifier(TemplatesAccessibilityID.defaultVariable(text))
        }
        .shadowMenuContent()
      } label: {
        Label(title: { Text("Insert Variable", tableName: "Templates") }, icon: { Image(systemName: "curlybraces") })
          .labelStyle(.iconOnly)
          .frame(minWidth: IconButton.side, minHeight: IconButton.side)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .fixedSize()
      .help(Text("Insert a variable", tableName: "Templates"))
      .accessibilityIdentifier(TemplatesAccessibilityID.defaultMenu)
    }
  }

  private var offers: [String] {
    let earlier = earlier.filter { draft.type != .date && draft.type != .number || $0.type == draft.type }.map { VariableText.variable($0.key) }
    return switch draft.type {
    case .date: ["{{today}}", "{{today:+1d}}", "{{today:+1w}}", "{{today:+1m}}"] + earlier
    case .number: ["{{week}}", "{{year}}"] + earlier
    default: ["{{today}}", "{{weekday}}", "{{week}}", "{{month}}", "{{year}}", "{{parent}}"] + earlier
    }
  }

  /// What a default with variables gives today.
  private var resolved: String? {
    guard draft.defaultText.contains("{{"), !draft.key.isEmpty else { return nil }
    let answers = TemplateForm.completed(SampleAnswers.make(for: earlier, named: "", in: context), for: earlier + [draft.field], in: context)
    let text = answers.date(of: draft.key).map { DateText.string($0, today: context.day) } ?? answers.text(of: draft.key)
    return text.isEmpty || text == draft.defaultText ? nil : text
  }

  private func variable(_ problems: [FolioError.Code]) -> some View {
    Section {
      TextField(Text("Variable name", tableName: "Templates"), text: Binding(get: { draft.key }, set: { draft.rename($0) }), inForm: true)
        .autocorrectionDisabled()
        #if os(iOS)
          .textInputAutocapitalization(.never)
        #endif
        .focused($focus, equals: .key)
        .accessibilityIdentifier(TemplatesAccessibilityID.questionKey)
    } header: {
      Text("In the content", tableName: "Templates").setupHeader()
    } footer: {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        problem(in: problems, among: [.formKeyInvalid, .formKeyReserved, .formKeyTaken])
        if FormKey.normalized(draft.key) == FormKey.title {
          ShadowSectionFooter(Text("The answer becomes the title of the page.", tableName: "Templates"))
        } else if !draft.key.isEmpty {
          ShadowSectionFooter(Text("Write \(VariableText.variable(draft.key)) where the answer goes.", tableName: "Templates"))
        }
        if draft.isRenamed, let old = draft.original?.key, used.contains(where: { FormKey.normalized($0) == FormKey.normalized(old) }) {
          ShadowSectionFooter(Text("The content still says \(VariableText.variable(old)). Change it there too.", tableName: "Templates").foregroundStyle(ShadowColor.warningText))
        }
      }
    }
  }

  @ViewBuilder
  private func problem(in problems: [FolioError.Code], among codes: [FolioError.Code]) -> some View {
    if let code = problems.first(where: codes.contains) {
      ShadowValidationMessage(Text(verbatim: TemplateErrors.words(code)), identifier: TemplatesAccessibilityID.questionProblem)
    }
  }
}
