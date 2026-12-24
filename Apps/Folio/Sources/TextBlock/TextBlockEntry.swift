import FolioCore
import ShadowDesignSystem
import SwiftUI

/// The words of one text block, edited in place. It reports what happens as events and shows what the page gives back; menus, bars and dialogs beside the text are its
/// own.
struct BlockTextEditor: View {
  let block: BlockID
  let text: RichText
  let style: BlockTextStyle
  let focus: BlockTextFocus?
  let isEditable: Bool
  let undo: BlockTextUndo?
  let commands: EditorCommandTarget?
  let identifier: String
  let label: Text?
  let onEvent: (BlockTextEvent) -> Void
  @State private var controller: BlockTextController
  @Environment(\.dynamicTypeSize) private var textSize
  @Environment(\.colorScheme) private var scheme
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(FolioServices.self) private var services: FolioServices?
  @Environment(FolioWindowModel.self) private var window: FolioWindowModel?

  /// `commands` lets the bars show which kind the block is and what cannot be done with it; without it they offer everything.
  init(
    block: BlockID, text: RichText, style: BlockTextStyle, focus: BlockTextFocus? = nil, isEditable: Bool = true, undo: BlockTextUndo? = nil,
    commands: EditorCommandTarget? = nil, identifier: String, label: Text? = nil, onEvent: @escaping (BlockTextEvent) -> Void
  ) {
    self.block = block
    self.text = text
    self.style = style
    self.focus = focus
    self.isEditable = isEditable
    self.undo = undo
    self.commands = commands
    self.identifier = identifier
    self.label = label
    self.onEvent = onEvent
    _controller = State(initialValue: BlockTextController(BlockTextController.Input(text: text, theme: BlockTextTheme(style: style))))
  }

  var body: some View {
    let theme = BlockTextTheme(style: style, textSize: textSize, scheme: scheme, isHighContrast: contrast == .increased)
    let directory = services.map(MentionDirectory.of)
    let input = BlockTextController.Input(
      text: text, theme: theme, looks: looks(in: directory), isEditable: isEditable, focus: focus, undo: undo, services: services, window: window, commands: commands,
      onEvent: onEvent)
    BlockTextRepresentable(controller: controller, input: input, identifier: identifier)
      .accessibilityLabel(label ?? Text("Text", tableName: "TextBlock"))
      .alignmentGuide(.firstTextBaseline) { _ in theme.firstBaseline }
      .overlay(alignment: .topLeading) { placeholder(theme) }
      .modifier(TextDialogs(controller: controller))
      .onChange(of: text, initial: true) { _, text in directory?.follow(text) }
      .id(block)
  }

  private func looks(in directory: MentionDirectory?) -> [InlineSpan: MentionLook] {
    guard text.spans.contains(where: \.style.isMention) else { return [:] }
    return directory?.looks(for: text, today: services?.day.today ?? CivilDate(.now, in: .current)) ?? [:]
  }

  @ViewBuilder
  private func placeholder(_ theme: BlockTextTheme) -> some View {
    if let words = style.placeholder, controller.isBlank {
      Text(verbatim: words)
        .font(theme.label(for: []))
        .foregroundStyle(ShadowColor.textPlaceholder)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
  }
}

/// The same words where nothing can be edited: previews, versions and conflicts.
struct BlockTextLabel: View {
  let text: RichText
  let style: BlockTextStyle
  @Environment(\.dynamicTypeSize) private var textSize
  @Environment(\.colorScheme) private var scheme
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(FolioServices.self) private var services: FolioServices?

  var body: some View {
    let theme = BlockTextTheme(style: style, textSize: textSize, scheme: scheme, isHighContrast: contrast == .increased)
    let directory = services.map(MentionDirectory.of)
    let looks = directory?.looks(for: text, today: services?.day.today ?? CivilDate(.now, in: .current)) ?? [:]
    Text(LabelRendering(theme: theme, looks: looks).attributed(text))
      .lineSpacing(theme.lineSpacing)
      .onChange(of: text, initial: true) { _, text in directory?.follow(text) }
  }
}
