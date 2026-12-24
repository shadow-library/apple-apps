import FolioCore
import ShadowDesignSystem
import SwiftUI

/// Everything about a template besides its content.
struct TemplateSetup: View {
  let model: TemplateModel
  let shown: TemplateModel.Shown
  @State private var question: QuestionDraft?
  @State private var section: SectionDraft?

  var body: some View {
    let template = shown.template
    Form {
      TemplateDetailsSection(model: model, template: template)
      if template.variant.known == nil { Section { NewerNote(consequence: Text("Until then no page can be made from it.", tableName: "Templates")) } }
      if !shown.detail.inspection.isClean || !shown.detail.inspection.sectionsWithUnknownCondition.isEmpty {
        TemplateWarnings(inspection: shown.detail.inspection) { question = QuestionDraft(answering: $0, besides: model.questions(template)) }
      }
      if template.variant == .page { TemplateOfferSection(model: model, shown: shown) }
      TemplateQuestionsSection(model: model, template: template) { question = $0 }
      TemplateConditionsSection(shown: shown, today: model.today) { section = $0 }
      if template.variant == .block { TemplateUsesSection(model: model) } else if template.variant.known != nil { TemplateRepeatSection(model: model, shown: shown) }
      TemplateVariablesSection(form: template.form, context: model.context) { model.copy($0) }
    }
    .formStyle(.grouped)
    .scrollDismissesKeyboard(.interactively)
    .task { if shown.template.variant == .block { await model.loadUses() } else { await model.loadDatabases() } }
    .sheet(item: $question) { draft in
      QuestionSheet(
        draft: draft, form: model.questions(template), used: shown.detail.inspection.variables, repeats: model.recurrence(template)?.isPaused == false, context: model.context
      ) {
        model.setForm($0)
      } onDelete: {
        model.deleteQuestion($0, of: template)
      }
    }
    .sheet(item: $section) { draft in
      SectionSheet(draft: draft, fields: template.form) { condition in
        if let section = draft.section { model.setCondition(condition, of: section) } else { model.addSection(condition, to: template.root) }
      } onShow: { section in
        model.show(section, of: template)
      } onRemove: {
        model.remove($0)
      }
    }
  }
}

extension View {
  /// A heading inside the grouped form of a panel.
  func setupHeader() -> some View { foregroundStyle(ShadowColor.textSecondary) }
}

/// The name, icon and summary. Words are saved a moment after the last key, and at once when the field or the screen is left.
private struct TemplateDetailsSection: View {
  let model: TemplateModel
  let template: TemplateRecord
  @State private var name: EditedText
  @State private var summary: EditedText
  @State private var isChoosingIcon = false
  @FocusState private var focus: Field?

  private enum Field {
    case name, summary
  }

  init(model: TemplateModel, template: TemplateRecord) {
    self.model = model
    self.template = template
    _name = State(initialValue: EditedText(template.name))
    _summary = State(initialValue: EditedText(template.summary))
  }

  var body: some View {
    Section {
      HStack(spacing: Spacing.space3) {
        iconButton
        TextField(text: $name.text, prompt: Text("Template name", tableName: "Templates")) { Text("Template name", tableName: "Templates") }
          .labelsHidden()
          .shadowFont(.headline)
          .focused($focus, equals: .name)
          .onSubmit(saveName)
          .accessibilityIdentifier(TemplatesAccessibilityID.setupName)
      }
      .onChange(of: template.name) { _, stored in name.receive(stored) }
      .onChange(of: focus) { old, _ in if old == .name { saveName() } }
      .task(id: name.text) { if await pause(name) { saveName() } }
      .task { if model.takeNameRequest() { focus = .name } }
      .onDisappear(perform: saveName)
      TextField(text: $summary.text, prompt: Text("What it is for", tableName: "Templates"), axis: .vertical) { Text("What it is for", tableName: "Templates") }
        .labelsHidden()
        .lineLimit(1...4)
        .focused($focus, equals: .summary)
        .onSubmit(saveSummary)
        .accessibilityIdentifier(TemplatesAccessibilityID.setupSummary)
        .onChange(of: template.summary) { _, stored in summary.receive(stored) }
        .onChange(of: focus) { old, _ in if old == .summary { saveSummary() } }
        .task(id: summary.text) { if await pause(summary) { saveSummary() } }
        .onDisappear(perform: saveSummary)
    }
  }

  private func pause(_ text: EditedText) async -> Bool {
    guard text.isChanged else { return false }
    try? await Task.sleep(for: .milliseconds(700))
    return !Task.isCancelled
  }

  private func saveName() { if let text = name.take() { model.rename(text) } }
  private func saveSummary() { if let text = summary.take() { model.setSummary(text) } }

  private var iconButton: some View {
    Button {
      isChoosingIcon = true
    } label: {
      PageIconView(icon: template.icon, variant: template.variant.known?.pageVariant ?? .page, side: Spacing.space6, isNewer: template.hasUnknownIcon)
        .frame(width: IconButton.side, height: IconButton.side)
        .background(ShadowColor.bgHover, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }
    .buttonStyle(.plain)
    .help(Text("Change the icon", tableName: "Templates"))
    .accessibilityLabel(Text("Icon", tableName: "Templates"))
    .accessibilityValue(template.hasUnknownIcon ? Text(NewerVersion.name) : Text(verbatim: ""))
    .accessibilityHint(Text("Opens the icon picker", tableName: "Templates"))
    .accessibilityIdentifier(TemplatesAccessibilityID.setupIcon)
    .popover(isPresented: $isChoosingIcon) {
      IconPicker(
        selection: Binding {
          template.icon
        } set: { icon in
          model.setIcon(icon)
          isChoosingIcon = false
        }, isNewer: template.hasUnknownIcon
      )
      .templateIconPicker()
    }
    .iconPictures()
  }
}

extension View {
  func templateIconPicker() -> some View {
    frame(minWidth: 300, idealWidth: 340, minHeight: 320, idealHeight: 400).presentationCompactAdaptation(.popover)
  }
}

/// What the content and the questions disagree about, each with the way out.
private struct TemplateWarnings: View {
  let inspection: TemplateInspection
  let onAnswer: (String) -> Void

  var body: some View {
    Section {
      ForEach(inspection.withoutQuestion, id: \.self) { name in
        VStack(alignment: .leading, spacing: Spacing.space2) {
          warning(Text("Nothing answers \(VariableText.variable(name)), so it stays in the page as written.", tableName: "Templates"))
          Button {
            onAnswer(name)
          } label: {
            Text("Add a Question for It", tableName: "Templates")
          }
          .buttonStyle(.shadowBordered)
          .accessibilityIdentifier(TemplatesAccessibilityID.addAnswering(name))
        }
      }
      ForEach(inspection.unreadable, id: \.self) { text in warning(Text("\(text) can’t be read. Check what follows the name.", tableName: "Templates")) }
      ForEach(inspection.unknownConditions, id: \.self) { name in
        warning(Text("A section asks for “\(name)”, which nothing answers. It never counts as answered.", tableName: "Templates"))
      }
      if !inspection.sectionsWithoutCondition.isEmpty {
        warning(Text("\(inspection.sectionsWithoutCondition.count) sections have no condition and always show.", tableName: "Templates"))
      }
      if !inspection.sectionsWithUnknownCondition.isEmpty {
        NewerNote(consequence: Text("\(inspection.sectionsWithUnknownCondition.count) sections have such a condition and always show here.", tableName: "Templates"))
      }
      ForEach(inspection.unusedQuestions, id: \.self) { key in
        warning(Text("The answer to \(VariableText.variable(key)) is not used anywhere.", tableName: "Templates"), isNote: true)
      }
    } header: {
      Text("Worth a look", tableName: "Templates").setupHeader()
    }
  }

  private func warning(_ text: Text, isNote: Bool = false) -> some View {
    Label {
      text.shadowFont(.subheadline).foregroundStyle(ShadowColor.textPrimary).fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: isNote ? "info.circle" : "exclamationmark.triangle").foregroundStyle(isNote ? ShadowColor.textSecondary : ShadowColor.warningText)
    }
  }
}

/// Whether a page template is offered everywhere or for the rows of one database.
private struct TemplateOfferSection: View {
  let model: TemplateModel
  let shown: TemplateModel.Shown

  var body: some View {
    Section {
      Picker(selection: Binding(get: { shown.template.database }, set: { model.setDatabase($0) })) {
        Text("Everywhere", tableName: "Templates").tag(PageID?.none)
        ForEach(databases) { database in Text("Rows of \(TemplateWords.pageTitle(database.title))", tableName: "Templates").tag(PageID?.some(database.id)) }
      } label: {
        Text("Offered for", tableName: "Templates")
      }
      .accessibilityIdentifier(TemplatesAccessibilityID.setupDatabase)
      if let database = shown.template.database {
        Toggle(isOn: Binding(get: { shown.isUsual }, set: { model.setUsual($0, of: database) })) { Text("Start each new row from it", tableName: "Templates") }
          .accessibilityIdentifier(TemplatesAccessibilityID.setupUsual)
      }
    }
  }

  private var databases: [PageSummary] {
    guard let own = shown.database, !model.databases.contains(where: { $0.id == own.id }) else { return model.databases }
    return [own] + model.databases
  }
}

/// Where a reusable block shows.
private struct TemplateUsesSection: View {
  let model: TemplateModel

  var body: some View {
    Section {
      ForEach(model.uses) { page in
        Button {
          model.window.navigator.push(.page(page.id))
        } label: {
          HStack(spacing: Spacing.space2) {
            PageIconView(icon: page.icon, variant: page.variant.known ?? .page)
            Text(verbatim: TemplateWords.pageTitle(page.title)).foregroundStyle(ShadowColor.textPrimary)
            Spacer(minLength: 0)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(TemplatesAccessibilityID.use(page.id))
      }
    } header: {
      Text("Shown on", tableName: "Templates").setupHeader()
    } footer: {
      if model.uses.isEmpty {
        Text("No page shows this block yet. Type / in a page and choose Synced Block, or insert it from a template.", tableName: "Templates")
      } else {
        Text("A change to its content shows on all of them.", tableName: "Templates")
      }
    }
  }
}

/// The variables to write into the content, each a click away from the clipboard.
private struct TemplateVariablesSection: View {
  let form: [FormField]
  let context: TemplateContext
  let onCopy: (String) -> Void

  var body: some View {
    let groups = VariableReference.groups(for: form, in: context)
    Section {
      ForEach(groups) { group in
        DisclosureGroup {
          ForEach(group.variables) { variable in row(variable) }
        } label: {
          Text(verbatim: group.title)
        }
      }
    } header: {
      Text("Variables", tableName: "Templates").setupHeader()
    } footer: {
      Text("Write these anywhere in the content, titles included. Choose one to copy it, or drag it into the page.", tableName: "Templates")
    }
  }

  private func row(_ variable: VariableReference) -> some View {
    Button {
      onCopy(variable.text)
    } label: {
      VStack(alignment: .leading, spacing: Spacing.space05) {
        Text(verbatim: variable.text).shadowFont(.callout).monospaced().foregroundStyle(ShadowColor.accentText)
        Text(verbatim: variable.meaning).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        if !variable.example.isEmpty { Text("Now: \(variable.example)", tableName: "Templates").shadowFont(.footnote).foregroundStyle(ShadowColor.textTertiary).lineLimit(2) }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(DragSourceButtonStyle { $0.buttonStyle(.plain) })
    .draggable(variable.text)
    .accessibilityElement(children: .combine)
    .accessibilityHint(Text("Copies it", tableName: "Templates"))
    .accessibilityIdentifier(TemplatesAccessibilityID.variable(variable.text))
  }
}
