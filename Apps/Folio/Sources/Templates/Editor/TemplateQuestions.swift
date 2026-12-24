import CoreTransferable
import FolioCore
import ShadowDesignSystem
import SwiftUI
import UniformTypeIdentifiers

/// The questions a template asks, in the order it asks them.
struct TemplateQuestionsSection: View {
  let model: TemplateModel
  let template: TemplateRecord
  let onEdit: (QuestionDraft) -> Void

  private var form: [FormField] { model.questions(template) }

  var body: some View {
    let form = form
    Section {
      ForEach(form) { field in
        QuestionRow(field: field, keys: form.map(\.key)) { action in perform(action, on: field) }
      }
      #if os(iOS)
        .onMove { model.setForm(ListOrder.moving(form, from: $0, to: $1)) }
      #endif
      Button {
        onEdit(QuestionDraft(nil, besides: form))
      } label: {
        Label(title: { Text("Add Question", tableName: "Templates") }, icon: { Image(systemName: "plus") })
      }
      .accessibilityIdentifier(TemplatesAccessibilityID.setupAddQuestion)
    } header: {
      Text("Questions", tableName: "Templates").setupHeader()
    } footer: {
      if form.isEmpty {
        Text("Asked before the page is made. Each answer fills in a variable of the content.", tableName: "Templates")
      }
    }
  }

  private func perform(_ action: QuestionRow.Action, on field: FormField) {
    let form = form
    switch action {
    case .edit: onEdit(QuestionDraft(field, besides: form.filter { $0.key != field.key }))
    case .copy: model.copy(VariableText.variable(field.key))
    case .move(let step): if let keys = ListOrder.moving(field.key, step, in: form.map(\.key)) { model.setForm(form.ordered(by: keys)) }
    case .drop(let key): if let keys = ListOrder.moving(key, onto: field.key, in: form.map(\.key)) { model.setForm(form.ordered(by: keys)) }
    case .delete: model.setForm(form.filter { $0.key != field.key })
    }
  }
}

nonisolated extension [FormField] {
  func ordered(by keys: [String]) -> [FormField] { keys.compactMap { key in first { $0.key == key } } }
}

/// A question on its way to another place in the form, within this app only.
nonisolated private struct QuestionDragItem: Codable, Transferable {
  let key: String

  static var transferRepresentation: some TransferRepresentation { CodableRepresentation(contentType: .json).visibility(.ownProcess) }
}

private struct QuestionRow: View {
  enum Action {
    case edit, copy, delete
    case move(ListOrder.Step)
    case drop(String)
  }

  let field: FormField
  let keys: [String]
  let onAction: (Action) -> Void
  @State private var isTargeted = false

  var body: some View {
    Button {
      onAction(.edit)
    } label: {
      HStack(spacing: Spacing.space3) {
        Image(systemName: field.type.systemImage).foregroundStyle(ShadowColor.textSecondary).frame(width: Spacing.space5).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 0) {
          Text(verbatim: field.label.isEmpty ? VariableText.words(field.key) : field.label).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary)
          Text(verbatim: detail).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        }
        Spacer(minLength: 0)
        Image(systemName: "chevron.forward").imageScale(.small).foregroundStyle(ShadowColor.textTertiary).accessibilityHidden(true)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .overlay(alignment: .top) { if isTargeted { ShadowColor.accent.frame(height: 2) } }
    #if os(macOS)
      .draggable(QuestionDragItem(key: field.key))
      .dropDestination(for: QuestionDragItem.self) { items, _ in
        guard let item = items.first, item.key != field.key, keys.contains(item.key) else { return false }
        onAction(.drop(item.key))
        return true
      } isTargeted: {
        isTargeted = $0
      }
    #endif
    .contextMenu {
      button(.edit).accessibilityIdentifier(TemplatesAccessibilityID.questionEdit)
      button(.copy).accessibilityIdentifier(TemplatesAccessibilityID.questionCopy)
      Divider()
      button(.move(.up)).disabled(!ListOrder.canMove(field.key, .up, in: keys)).accessibilityIdentifier(TemplatesAccessibilityID.questionUp)
      button(.move(.down)).disabled(!ListOrder.canMove(field.key, .down, in: keys)).accessibilityIdentifier(TemplatesAccessibilityID.questionDown)
      Divider()
      button(.delete).accessibilityIdentifier(TemplatesAccessibilityID.questionDelete)
    }
    .accessibilityElement(children: .combine)
    .accessibilityActions {
      button(.copy)
      if ListOrder.canMove(field.key, .up, in: keys) { button(.move(.up)) }
      if ListOrder.canMove(field.key, .down, in: keys) { button(.move(.down)) }
      button(.delete)
    }
    .accessibilityIdentifier(TemplatesAccessibilityID.question(field.key))
  }

  private var detail: String {
    let variable = VariableText.variable(field.key)
    return field.isRequired && field.type != .toggle ? String(localized: "\(variable), required", table: "Templates") : variable
  }

  @ViewBuilder
  private func button(_ action: Action) -> some View {
    switch action {
    case .edit: Button { onAction(action) } label: { Label(title: { Text("Edit Question…", tableName: "Templates") }, icon: { Image(systemName: "pencil") }) }
    case .copy: Button { onAction(action) } label: { Label(title: { Text("Copy Variable", tableName: "Templates") }, icon: { Image(systemName: "doc.on.doc") }) }
    case .move(.up): Button { onAction(action) } label: { Label(title: { Text("Move Up", tableName: "Templates") }, icon: { Image(systemName: "arrow.up") }) }
    case .move(.down): Button { onAction(action) } label: { Label(title: { Text("Move Down", tableName: "Templates") }, icon: { Image(systemName: "arrow.down") }) }
    case .delete:
      Button(role: .destructive) { onAction(action) } label: { Label(title: { Text("Delete Question", tableName: "Templates") }, icon: { Image(systemName: "trash") }) }
    case .drop: EmptyView()
    }
  }
}
