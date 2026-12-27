import FolioCore
import Foundation
import ShadowDesignSystem
import SwiftUI

/// The formula editor: the text, what can come next, what is wrong and what it gives for a row.
struct FormulaPage: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  let property: PropertyID
  @Environment(PanelPath.self) private var path

  var body: some View {
    if let editing = path.formula, editing.property == property {
      FormulaEditorView(model: model, snapshot: snapshot, editing: editing)
    } else {
      ShadowLoading(Text("Loading", tableName: "Database"))
        .task {
          let (workspace, database) = (model.services.workspace, model.database)
          model.window.perform(DatabaseErrors.headline) {
            do {
              let properties = try await workspace.read { try $0.properties(of: database) }
              guard path.current == .formula(property) else { return }
              path.edit(FormulaEditing(property, in: properties, model: model))
            } catch {
              path.leave(.formula(property))
              throw error
            }
          }
        }
    }
  }
}

private struct FormulaEditorView: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  @Bindable var editing: FormulaEditing
  @Environment(PanelPath.self) private var path
  @FocusState private var isFocused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      field
      if let call = editing.call { FormulaCallHint(call: call) }
      ScrollView {
        VStack(alignment: .leading, spacing: Spacing.space4) {
          if !editing.check.issues.isEmpty, !editing.typed.isEmpty { issues }
          if isFocused || editing.typed.isEmpty { suggestions }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .scrollBounceBehavior(.basedOnSize)
      FormulaPreviewView(model: model, snapshot: snapshot, property: editing.property, stored: editing.check.stored)
      HStack(spacing: Spacing.space2) {
        Button {
          path.push(.formulaHelp)
        } label: {
          Label(title: { Text("Formula Reference", tableName: "Database") }, icon: { Image(systemName: "questionmark.circle") })
        }
        .buttonStyle(.shadowPlain)
        .accessibilityIdentifier(DatabaseAccessibilityID.formulaHelp)
        Spacer(minLength: 0)
        Button {
          path.leave(.formula(editing.property))
          if !path.canGoBack { path.settle(closing: true) }
        } label: {
          Text("Save Formula", tableName: "Database")
        }
        .buttonStyle(.shadowFilled)
        .disabled(!editing.canSave || !editing.isChanged)
        .accessibilityIdentifier(DatabaseAccessibilityID.formulaSave)
      }
    }
    .padding(Spacing.space4)
    .disabled(model.isLocked)
    .onAppear { isFocused = true }
  }

  private var field: some View {
    TextEditor(text: $editing.typed, selection: $editing.selection)
      .shadowFont(.monoBody)
      .scrollContentBackground(.hidden)
      .autocorrectionDisabled()
      #if os(iOS)
        .textInputAutocapitalization(.never)
      #endif
      .focused($isFocused)
      .onKeyPress(.tab) { editing.acceptHighlighted() ? .handled : .ignored }
      .onKeyPress(.downArrow) { arrow(1) }
      .onKeyPress(.upArrow) { arrow(-1) }
      .padding(Spacing.space2)
      .frame(minHeight: 72, maxHeight: 132)
      .background(ShadowColor.surfaceWell, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
      .overlay { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).strokeBorder(isFocused ? ShadowColor.borderFocus : ShadowColor.borderDefault) }
      .accessibilityLabel(Text("Formula", tableName: "Database"))
      .accessibilityIdentifier(DatabaseAccessibilityID.formulaText)
  }

  /// In a formula of one line the arrows choose among the suggestions; in a longer one they move between its lines.
  private func arrow(_ step: Int) -> KeyPress.Result {
    guard !editing.typed.contains(where: \.isNewline) else { return .ignored }
    return editing.move(step) ? .handled : .ignored
  }

  private var issues: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      ForEach(Array(editing.check.issues.prefix(5).enumerated()), id: \.offset) { index, issue in
        Button {
          editing.select(issue)
          isFocused = true
        } label: {
          Label {
            VStack(alignment: .leading, spacing: 0) {
              Text(FormulaWords.message(for: issue)).multilineTextAlignment(.leading)
              let excerpt = editing.excerpt(of: issue)
              if !excerpt.isEmpty { Text(verbatim: excerpt).shadowFont(.monoBody).foregroundStyle(ShadowColor.textSecondary).lineLimit(1) }
            }
          } icon: {
            Image(systemName: issue.fault.isBlocking ? "exclamationmark.octagon" : "exclamationmark.triangle")
              .foregroundStyle(issue.fault.isBlocking ? ShadowColor.dangerText : ShadowColor.warningText)
          }
          .foregroundStyle(ShadowColor.textPrimary)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("Shows the place", tableName: "Database"))
        .accessibilityIdentifier(DatabaseAccessibilityID.formulaIssue(String(index)))
      }
    }
  }

  private var suggestions: some View {
    LazyVStack(alignment: .leading, spacing: 0) {
      ForEach(Array(editing.suggestions.enumerated()), id: \.element.id) { index, item in
        Button {
          editing.accept(item)
          isFocused = true
        } label: {
          HStack(spacing: Spacing.space2) {
            Image(systemName: symbol(of: item)).foregroundStyle(ShadowColor.textSecondary).frame(width: Spacing.space5)
            Text(verbatim: item.label).shadowFont(.monoBody).lineLimit(1)
            Spacer(minLength: Spacing.space2)
            if let summary = summary(of: item) { Text(summary).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).lineLimit(1) }
          }
          .choiceRow(isHighlighted: index == editing.highlighted)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(DatabaseAccessibilityID.formulaSuggestion(RowKey.make(item.id)))
      }
    }
  }

  private func symbol(of item: FormulaCompletion.Item) -> String {
    switch item.subject {
    case .property(let key): snapshot.field(key).map { DatabaseWords.symbol(of: $0.form) } ?? "textformat"
    case .function: "function"
    case .constant: "equal.circle"
    case .variable: "x.squareroot"
    }
  }

  private func summary(of item: FormulaCompletion.Item) -> LocalizedStringResource? {
    guard case .function(let function) = item.subject else { return nil }
    return FormulaCatalog.entry(for: function).map { FormulaWords.description(of: $0) }
  }
}

/// The function around the caret with the argument that is being typed.
private struct FormulaCallHint: View {
  let call: FormulaCompletion.Call

  var body: some View {
    let signature = call.function.signature
    HStack(spacing: Spacing.space2) {
      Text(verbatim: signature.text).shadowFont(.monoBody).foregroundStyle(ShadowColor.textSecondary).lineLimit(1).truncationMode(.middle)
      if let parameter = signature.parameter(at: call.argument) {
        Text(verbatim: parameter.name).shadowFont(.monoBody).foregroundStyle(ShadowColor.accentText).lineLimit(1).layoutPriority(1)
      }
    }
    .accessibilityElement(children: .combine)
  }
}

private struct FormulaPreviewView: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  let property: PropertyID
  let stored: String?
  @State private var index = 0
  @State private var preview: FormulaPreview?

  private struct Request: Hashable {
    let stored: String?
    let row: PageID?
  }

  private var row: DatabaseRow? { snapshot.rows.indices.contains(index) ? snapshot.rows[index] : snapshot.rows.first }

  var body: some View {
    if snapshot.rows.isEmpty {
      PanelNote(Text("Add a row to see what the formula gives.", tableName: "Database"))
    } else {
      HStack(spacing: Spacing.space1) {
        VStack(alignment: .leading, spacing: Spacing.space05) {
          Text(verbatim: DatabaseWords.title(of: row.map { PageLabel(title: $0.title, icon: nil) })).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
            .lineLimit(1)
          result
        }
        .accessibilityElement(children: .combine)
        Spacer(minLength: Spacing.space2)
        IconButton(title: Text("Previous Row", tableName: "Database"), systemImage: "chevron.up", identifier: DatabaseAccessibilityID.formulaPreviousRow) { index -= 1 }
          .disabled(index <= 0)
        IconButton(title: Text("Next Row", tableName: "Database"), systemImage: "chevron.down", identifier: DatabaseAccessibilityID.formulaNextRow) { index += 1 }
          .disabled(index >= snapshot.rows.count - 1)
      }
      .task(id: Request(stored: stored, row: row?.id)) { await load() }
    }
  }

  @ViewBuilder
  private var result: some View {
    if let preview, let field = snapshot.field(.property(property)) {
      if case .empty = preview.value {
        Text("Empty", tableName: "Database").foregroundStyle(ShadowColor.textTertiary)
      } else {
        CellView(value: preview.value, field: field, lookup: preview.lookup, style: .card)
      }
    } else {
      Text(verbatim: "–").foregroundStyle(ShadowColor.textTertiary)
    }
  }

  private func load() async {
    guard let stored, let row else {
      preview = nil
      return
    }
    try? await Task.sleep(for: .milliseconds(200))
    guard !Task.isCancelled else { return }
    let workspace = model.services.workspace
    let context = DatabaseContext(workspace.moment(), firstWeekday: model.firstWeekday, formulas: FormulaEngine.compile)
    let loaded = try? await workspace.read { try FormulaPreview.load(stored, for: row.id, context, in: $0) }
    if !Task.isCancelled { preview = loaded.flatMap(\.self) }
  }
}

/// Everything the formula language has, by category, with an example of each.
struct FormulaHelpPage: View {
  @State private var search = ""
  @FocusState private var isFocused: Bool

  var body: some View {
    VStack(spacing: 0) {
      TextField(text: $search, prompt: Text("Find a function", tableName: "Database").shadowPrompt()) { Text("Find a function", tableName: "Database") }
        .focused($isFocused)
        .autocorrectionDisabled()
        .shadowField(isFocused: isFocused, identifier: DatabaseAccessibilityID.formulaHelpSearch)
        .padding(Spacing.space4)
      ScrollView {
        LazyVStack(alignment: .leading, spacing: Spacing.space4) {
          ForEach(FormulaCategory.allCases, id: \.self) { category in
            let entries = FormulaCatalog.entries(in: category).filter(matches)
            if !entries.isEmpty {
              PanelHeading(Text(FormulaWords.name(of: category)))
              ForEach(entries) { FormulaHelpEntry(entry: $0) }
            }
          }
        }
        .padding(.horizontal, Spacing.space4)
        .padding(.bottom, Spacing.space4)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
  }

  private func matches(_ entry: FormulaCatalogEntry) -> Bool {
    search.isEmpty || NewChoice.matches("\(entry.id) \(entry.usage) \(String(localized: FormulaWords.description(of: entry)))", search)
  }
}

private struct FormulaHelpEntry: View {
  let entry: FormulaCatalogEntry

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      Text(verbatim: entry.usage).shadowFont(.monoBody).fontWeight(.semibold).foregroundStyle(ShadowColor.textPrimary)
      Text(FormulaWords.description(of: entry)).foregroundStyle(ShadowColor.textSecondary)
      VStack(alignment: .leading, spacing: Spacing.space05) {
        Text(verbatim: entry.example)
        if let result = entry.result {
          Text(verbatim: "→ \(result)").foregroundStyle(ShadowColor.textSecondary)
        }
      }
      .shadowFont(.monoBody)
      .padding(Spacing.space2)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(ShadowColor.surfaceWell, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
    }
    .textSelection(.enabled)
    .accessibilityElement(children: .combine)
  }
}
