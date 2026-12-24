import FolioCore
import ShadowDesignSystem
import SwiftUI

struct BlockSheetView: View {
  let sheet: BlockSheet
  let context: BlockContext

  var body: some View {
    switch sheet {
    case .address(let block): AddressSheet(context: context, block: block)
    case .textLink: TextLinkSheet(context: context)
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
    frame(maxWidth: .infinity, alignment: .leading)
      .shadowSheetGutter()
      .padding(.vertical, Spacing.space4)
      .shadowFittedDetents()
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
      AddressField(address: $address, isValid: normalized != nil).focused($focus, equals: .address).onSubmit { focus = .title }
        .shadowField(isFocused: focus == .address, identifier: BlocksAccessibilityID.addressField)
      TextField(text: $title) { Text("Title", tableName: "Blocks") }
        .focused($focus, equals: .title)
        .submitLabel(.done)
        .onSubmit(save)
        .shadowField(isFocused: focus == .title, identifier: BlocksAccessibilityID.addressTitle)
      TextField(text: $summary, axis: .vertical) { Text("Description", tableName: "Blocks") }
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
    .shadowSheetStyle(.form)
  }

  private func save() {
    guard let normalized else {
      focus = .address
      return
    }
    let (title, summary) = (title.trimmingCharacters(in: .whitespacesAndNewlines), summary.trimmingCharacters(in: .whitespacesAndNewlines))
    let fill: (inout BlockAttributes) -> Void = { attributes in
      attributes.url = normalized
      attributes.linkTitle = title.isEmpty ? nil : title
      attributes.linkSummary = summary.isEmpty ? nil : summary
    }
    if let block {
      context.model.perform { $0.updateAttributes(of: [block], fill) }
    } else {
      var new = Block(.bookmark)
      fill(&new.attributes)
      context.model.insert(new)
    }
    dismiss()
  }
}

private struct AddressField: View {
  @Binding var address: String
  let isValid: Bool

  var body: some View {
    TextField(text: $address, prompt: Text(verbatim: "https://example.com")) { Text("Address", tableName: "Blocks") }
      .autocorrectionDisabled()
      .submitLabel(.next)
      #if os(iOS)
        .keyboardType(.URL)
        .textInputAutocapitalization(.never)
        .textContentType(.URL)
      #endif
  }
}

/// The address behind the selected words, or behind the link the caret is in.
private struct TextLinkSheet: View {
  let context: BlockContext
  @State private var address: String
  @State private var hasLink: Bool
  @FocusState private var isFocused: Bool
  @Environment(\.dismiss) private var dismiss

  init(context: BlockContext) {
    self.context = context
    let link = context.model.editor.link
    _address = State(initialValue: link?.url ?? "")
    _hasLink = State(initialValue: link != nil)
  }

  private var isValid: Bool { LinkAddress.normalized(address) != nil }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space4) {
      AddressField(address: $address, isValid: isValid).focused($isFocused).onSubmit(save)
        .shadowField(isFocused: isFocused, identifier: BlocksAccessibilityID.linkField)
      if hasLink {
        Button(role: .destructive) {
          context.model.perform { $0.setLink(nil) }
          dismiss()
        } label: {
          Text("Remove Link", tableName: "Blocks")
        }
        .buttonStyle(.shadowPlain)
        .accessibilityIdentifier(BlocksAccessibilityID.linkRemove)
      }
    }
    .smallForm()
    .onAppear { isFocused = true }
    .shadowSheetHeader(
      hasLink ? Text("Edit Link", tableName: "Blocks") : Text("Add Link", tableName: "Blocks"),
      cancel: ShadowSheetCancel(Text("Cancel", tableName: "Blocks"), identifier: BlocksAccessibilityID.linkCancel) { dismiss() },
      confirm: ShadowSheetConfirm(Text("Save", tableName: "Blocks"), isDisabled: !isValid, submitShortcut: true, identifier: BlocksAccessibilityID.linkSave, action: save)
    )
    .shadowSheetStyle(.form)
  }

  private func save() {
    guard isValid else { return }
    context.model.perform { $0.setLink(address) }
    dismiss()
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
          context.model.mention(.date(date), named: DateText.string(date))
          dismiss()
        }
      )
      .shadowSheetStyle(.form)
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
  @State private var icon: PageIcon?
  @Environment(\.dismiss) private var dismiss

  init(context: BlockContext, block: BlockID) {
    self.context = context
    self.block = block
    _icon = State(initialValue: context.tree[block]?.attributes.icon)
  }

  var body: some View {
    IconPicker(selection: $icon)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .shadowSheetHeader(
        Text("Icon", tableName: "Blocks"), contentInsets: .none,
        cancel: ShadowSheetCancel(Text("Cancel", tableName: "Blocks"), identifier: BlocksAccessibilityID.iconCancel) { dismiss() },
        confirm: ShadowSheetConfirm(Text("Save", tableName: "Blocks"), submitShortcut: true, identifier: BlocksAccessibilityID.iconSave) {
          context.model.perform { [icon] editor in editor.updateAttributes(of: [block]) { $0.icon = icon } }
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
  @State private var condition: TemplateCondition?
  @Environment(\.dismiss) private var dismiss

  init(context: BlockContext, block: BlockID?) {
    self.context = context
    self.block = block
    _condition = State(initialValue: block.flatMap { context.tree[$0]?.attributes.condition })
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
      ConditionEditor(condition: $condition, fields: fields)
    }
    .smallForm()
    .shadowSheetHeader(
      Text("Condition", tableName: "Blocks"), cancel: ShadowSheetCancel(Text("Cancel", tableName: "Blocks"), identifier: BlocksAccessibilityID.conditionCancel) { dismiss() },
      confirm: ShadowSheetConfirm(Text("Save", tableName: "Blocks"), submitShortcut: true, identifier: BlocksAccessibilityID.conditionSave, action: save)
    )
    .shadowSheetStyle(.form)
  }

  private func save() {
    if let block {
      context.model.perform { [condition] editor in editor.updateAttributes(of: [block]) { $0.condition = condition } }
    } else {
      var section = Block(.conditional)
      section.attributes.condition = condition
      context.model.perform { $0.insertBlock(BlockBranch(section, [BlockBranch(Block())])) }
    }
    dismiss()
  }
}
