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
        QuestionRow(field: field, keys: form.map(\.key)) { action in
          perform(action, on: field)
        } onDrop: { key in
          if let keys = ListOrder.moving(key, onto: field.key, in: form.map(\.key)) { model.setForm(form.ordered(by: keys)) }
        }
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
        ShadowSectionFooter(Text("Asked before the page is made. Each answer fills in a variable of the content.", tableName: "Templates"))
      }
    }
  }

  private func perform(_ action: QuestionRow.Action, on field: FormField) {
    let form = form
    switch action {
    case .edit: onEdit(QuestionDraft(field, besides: form.filter { $0.key != field.key }))
    case .copy: model.copy(VariableText.variable(field.key))
    case .move(let step): if let keys = ListOrder.moving(field.key, step, in: form.map(\.key)) { model.setForm(form.ordered(by: keys)) }
    case .delete: model.deleteQuestion(field.key, of: template)
    }
  }
}

/// A question on its way to another place in the form.
nonisolated private struct QuestionDragItem: Codable, Transferable {
  let key: String

  static var transferRepresentation: some TransferRepresentation { CodableRepresentation(contentType: .folioTemplateItem) }
}

private struct QuestionRow: View {
  enum Action {
    case edit, copy, delete
    case move(ListOrder.Step)
  }

  let field: FormField
  let keys: [String]
  let onAction: (Action) -> Void
  /// Another question was dropped here, named by its key.
  let onDrop: (String) -> Void
  @State private var isTargeted = false

  var body: some View {
    Button {
      onAction(.edit)
    } label: {
      HStack(spacing: Spacing.space3) {
        Image(systemName: field.unknownType == nil ? field.type.systemImage : NewerVersion.symbol)
          .foregroundStyle(ShadowColor.textSecondary)
          .frame(width: Spacing.space5)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 0) {
          Text(verbatim: field.label.isEmpty ? VariableText.words(field.key) : field.label).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary)
          Text(verbatim: detail).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        }
        Spacer(minLength: 0)
        Image(systemName: "chevron.forward").imageScale(.small).foregroundStyle(ShadowColor.textTertiary).accessibilityHidden(true)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(DragSourceButtonStyle { $0.buttonStyle(.plain) })
    .overlay(alignment: .top) { if isTargeted { ShadowColor.accent.frame(height: 2) } }
    #if os(macOS)
      .draggable(QuestionDragItem(key: field.key))
      .dropDestination(for: QuestionDragItem.self) { items, _ in
        guard let item = items.first, item.key != field.key, keys.contains(item.key) else { return false }
        onDrop(item.key)
        return true
      } isTargeted: {
        isTargeted = $0
      }
    #endif
    .contextMenu {
      Group {
        button(.edit).accessibilityIdentifier(TemplatesAccessibilityID.questionEdit)
        button(.copy).accessibilityIdentifier(TemplatesAccessibilityID.questionCopy)
        Divider()
        button(.move(.up)).disabled(!ListOrder.canMove(field.key, .up, in: keys)).accessibilityIdentifier(TemplatesAccessibilityID.questionUp)
        button(.move(.down)).disabled(!ListOrder.canMove(field.key, .down, in: keys)).accessibilityIdentifier(TemplatesAccessibilityID.questionDown)
        Divider()
        button(.delete).accessibilityIdentifier(TemplatesAccessibilityID.questionDelete)
      }
      .shadowMenuContent()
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
    if field.unknownType != nil { return "\(variable) · \(String(localized: NewerVersion.name))" }
    return field.isRequired && field.type != .toggle ? String(localized: "\(variable), required", table: "Templates") : variable
  }

  private func button(_ action: Action) -> some View {
    Button(role: action.isDestructive ? .destructive : nil) {
      onAction(action)
    } label: {
      Label(title: { action.title }, icon: { Image(systemName: action.systemImage) })
    }
  }
}

extension QuestionRow.Action {
  fileprivate var isDestructive: Bool { if case .delete = self { true } else { false } }

  fileprivate var title: Text {
    switch self {
    case .edit: Text("Edit Question…", tableName: "Templates")
    case .copy: Text("Copy Variable", tableName: "Templates")
    case .move(.up): Text("Move Up", tableName: "Templates")
    case .move(.down): Text("Move Down", tableName: "Templates")
    case .delete: Text("Delete Question", tableName: "Templates")
    }
  }

  fileprivate var systemImage: String {
    switch self {
    case .edit: "pencil"
    case .copy: "doc.on.doc"
    case .move(.up): "arrow.up"
    case .move(.down): "arrow.down"
    case .delete: "trash"
    }
  }
}
