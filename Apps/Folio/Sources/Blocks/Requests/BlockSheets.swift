import FolioCore
import ShadowDesignSystem
import SwiftUI

struct BlockSheetView: View {
  let sheet: BlockSheet
  let context: BlockContext

  var body: some View {
    switch sheet {
    case .address(let block): AddressSheet(context: context, block: block)
    case .page(let purpose): PageChoiceSheet(context: context, purpose: purpose)
    case .date: DateMentionSheet(context: context)
    case .icon(let block): CalloutIconSheet(context: context, block: block)
    case .condition(let block): ConditionSheet(context: context, block: block)
    case .reusable: ReusableSheet(context: context)
    case .save(let blocks): SaveBlocksSheet(page: context.model.page, blocks: blocks)
    }
  }
}

/// A short form that takes the height it needs.
extension View {
  fileprivate func smallForm() -> some View {
    #if os(macOS)
      fieldsSheet()
    #else
      frame(maxWidth: .infinity, alignment: .leading)
        .shadowSheetGutter()
        .padding(.vertical, Spacing.space4)
        .shadowFittedDetents()
    #endif
  }
}

/// A web bookmark: its address, and the words the owner gives it, since nothing is ever read from the web.
private struct AddressSheet: View {
  private enum Field: Hashable { case address, title, summary }

  let context: BlockContext
  let block: BlockID?
  @State private var address: String
  @State private var title: String
  @State private var summary: String
  @State private var isSaved = false
  @FocusState private var focus: Field?
  @Environment(\.dismiss) private var dismiss

  init(context: BlockContext, block: BlockID?) {
    self.context = context
    self.block = block
    let attributes = block.flatMap { context.tree[$0]?.attributes }
    _address = State(initialValue: attributes?.url ?? "")
    _title = State(initialValue: attributes?.linkTitle ?? "")
    _summary = State(initialValue: attributes?.linkSummary ?? "")
  }

  private var normalized: String? { LinkAddress.normalized(address) }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space4) {
      AddressField(address: $address).focused($focus, equals: .address).onSubmit { focus = .title }
        .shadowField(isFocused: focus == .address, identifier: BlocksAccessibilityID.addressField)
      TextField(Text("Title", tableName: "Blocks"), text: $title)
        .focused($focus, equals: .title)
        .submitLabel(.done)
        .onSubmit(save)
        .shadowField(isFocused: focus == .title, identifier: BlocksAccessibilityID.addressTitle)
      TextField(Text("Description", tableName: "Blocks"), text: $summary, axis: .vertical)
        .lineLimit(2...5)
        .focused($focus, equals: .summary)
        .shadowField(isFocused: focus == .summary, identifier: BlocksAccessibilityID.addressSummary)
      Text("The page itself is never loaded, so its title is yours to write.", tableName: "Blocks").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
    }
    .smallForm()
    .onAppear { focus = .address }
    .shadowSheetHeader(
      block == nil ? Text("New Web Bookmark", tableName: "Blocks") : Text("Edit Web Bookmark", tableName: "Blocks"),
      cancel: ShadowSheetCancel(Text("Cancel", tableName: "Blocks"), identifier: BlocksAccessibilityID.addressCancel) { dismiss() },
      confirm: ShadowSheetConfirm(
        Text("Save", tableName: "Blocks"), isDisabled: normalized == nil, submitShortcut: true, identifier: BlocksAccessibilityID.addressSave, action: save)
    )
    .shadowSheetStyle(LibraryMetrics.fieldsSheetStyle)
  }

  private func save() {
    guard let normalized else {
      focus = .address
      return
    }
    // Return in the title reaches both the field and the Save button.
    guard !isSaved else { return }
    isSaved = true
    let (title, summary) = (title.trimmingCharacters(in: .whitespacesAndNewlines), summary.trimmingCharacters(in: .whitespacesAndNewlines))
    let fill: (inout BlockAttributes) -> Void = { attributes in
      attributes.url = normalized
      attributes.linkTitle = title.isEmpty ? nil : title
      attributes.linkSummary = summary.isEmpty ? nil : summary
    }
    if let block {
      context.perform { $0.updateAttributes(of: [block], fill) }
    } else {
      var new = Block(.bookmark)
      fill(&new.attributes)
      context.activated().insert(new)
    }
    dismiss()
  }
}

private struct AddressField: View {
  @Binding var address: String

  var body: some View {
    TextField(text: $address, prompt: Text(verbatim: "https://example.com").shadowPrompt()) { Text("Address", tableName: "Blocks") }
      .autocorrectionDisabled()
      .submitLabel(.next)
      #if os(iOS)
        .keyboardType(.URL)
        .textInputAutocapitalization(.never)
        .textContentType(.URL)
      #endif
  }
}

private struct DateMentionSheet: View {
  let context: BlockContext
  @State private var value: DateValue?
  @Environment(FolioServices.self) private var services
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let today = services.day.today
    DateValueEditor(value: Binding(get: { value ?? DateValue(today) }, set: { value = $0 }), today: today)
      .smallForm()
      .shadowSheetHeader(
        Text("Insert a Date", tableName: "Blocks"),
        cancel: ShadowSheetCancel(Text("Cancel", tableName: "Blocks"), identifier: BlocksAccessibilityID.dateCancel) { dismiss() },
        confirm: ShadowSheetConfirm(Text("Insert", tableName: "Blocks"), submitShortcut: true, identifier: BlocksAccessibilityID.dateInsert) {
          let date = value ?? DateValue(today)
          context.activated().mention(.date(date), named: DateText.string(date))
          dismiss()
        }
      )
      .shadowSheetStyle(LibraryMetrics.fieldsSheetStyle)
  }
}

extension PageEditorModel {
  /// Puts a mention at the caret, or in a new line when whole blocks are selected.
  func mention(_ target: InlineTarget, named name: String) {
    if case .text = editor.selection {
      perform { $0.insertMention(target, label: name) }
    } else {
      var style = InlineStyle()
      style.target = target
      insert(Block(.paragraph, RichText(name, style)))
    }
  }
}

private struct CalloutIconSheet: View {
  let context: BlockContext
  let block: BlockID
  @State private var icon: StoredDraft<PageIcon>
  @Environment(\.dismiss) private var dismiss

  init(context: BlockContext, block: BlockID) {
    self.context = context
    self.block = block
    _icon = State(initialValue: context.tree[block]?.attributes.iconDraft ?? StoredDraft(nil, isNewer: false))
  }

  var body: some View {
    IconPicker(selection: $icon.value, isNewer: icon.isNewer)
      .frame(maxWidth: .infinity, minHeight: LibraryMetrics.sheetPickerHeight, maxHeight: .infinity)
      .shadowSheetHeader(
        Text("Icon", tableName: "Blocks"), contentInsets: .none,
        cancel: ShadowSheetCancel(Text("Cancel", tableName: "Blocks"), identifier: BlocksAccessibilityID.iconCancel) { dismiss() },
        confirm: ShadowSheetConfirm(Text("Save", tableName: "Blocks"), submitShortcut: true, identifier: BlocksAccessibilityID.iconSave) {
          context.perform { [icon] editor in editor.updateAttributes(of: [block]) { $0.take(icon) } }
          dismiss()
        }
      )
      .shadowSheetStyle(.form)
  }
}

/// The rule a section of a template is kept by.
private struct ConditionSheet: View {
  let context: BlockContext
  let block: BlockID?
  @State private var condition: StoredDraft<TemplateCondition>
  @Environment(\.dismiss) private var dismiss

  init(context: BlockContext, block: BlockID?) {
    self.context = context
    self.block = block
    _condition = State(initialValue: block.flatMap { context.tree[$0]?.attributes.conditionDraft } ?? StoredDraft(nil, isNewer: false))
  }

  var body: some View {
    let fields = context.surface.template?.form ?? []
    VStack(alignment: .leading, spacing: Spacing.space4) {
      if fields.isEmpty {
        Text(
          "A condition asks about an answer. This template has no questions yet; add one to its form, then come back.", tableName: "Blocks"
        )
        .shadowFont(.callout)
        .foregroundStyle(ShadowColor.textSecondary)
        .accessibilityIdentifier(BlocksAccessibilityID.conditionEmpty)
      } else {
        Text("What is in this section goes into a new page only when the condition holds.", tableName: "Blocks").shadowFont(.callout)
          .foregroundStyle(ShadowColor.textSecondary)
      }
      StoredConditionEditor(condition: $condition, fields: fields)
    }
    .smallForm()
    .shadowSheetHeader(
      Text("Condition", tableName: "Blocks"), cancel: ShadowSheetCancel(Text("Cancel", tableName: "Blocks"), identifier: BlocksAccessibilityID.conditionCancel) { dismiss() },
      confirm: ShadowSheetConfirm(Text("Save", tableName: "Blocks"), submitShortcut: true, identifier: BlocksAccessibilityID.conditionSave, action: save)
    )
    .shadowSheetStyle(LibraryMetrics.fieldsSheetStyle)
  }

  private func save() {
    if let block {
      context.perform { [condition] editor in editor.updateAttributes(of: [block]) { $0.take(condition) } }
    } else {
      var section = Block(.conditional)
      section.attributes.take(condition)
      context.perform { $0.insertBlock(BlockBranch(section, [BlockBranch(Block())])) }
    }
    dismiss()
  }
}

nonisolated extension BlockAttributes {
  var iconDraft: StoredDraft<PageIcon> { StoredDraft(icon, isNewer: hasUnknownIcon) }
  var conditionDraft: StoredDraft<TemplateCondition> { StoredDraft(condition, isNewer: holdsUnknownCondition) }

  // A sheet that is saved as it was opened writes nothing, also not over what it could read only in part.
  mutating func take(_ draft: StoredDraft<PageIcon>) { if !draft.isNewer, draft != iconDraft { icon = draft.value } }
  mutating func take(_ draft: StoredDraft<TemplateCondition>) { if !draft.isNewer, draft != conditionDraft { condition = draft.value } }
}
