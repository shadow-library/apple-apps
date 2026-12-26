import ShadowDesignSystem
import SwiftUI

struct ChapterFormatBar: View {
  let editor: ChapterEditorModel
  let onPlaceImage: () -> Void

  var body: some View {
    HStack(spacing: Spacing.space1) {
      ForEach(ChapterFormat.inline, id: \.self) { format in
        button(format).keyboardShortcut(format.shortcut)
      }
      Divider().frame(height: 20)
      button(.systemPanel)
      button(.table)
      Button {
        onPlaceImage()
      } label: {
        Label(title: { Text("Scene Image…", tableName: "Images") }, icon: { Image(systemName: "photo") })
      }
      .accessibilityIdentifier(ChapterAccessibilityID.editorPlaceImage)
      insertMenu
    }
    .labelStyle(.iconOnly)
    .buttonStyle(FormatButtonStyle())
    .padding(.horizontal, Spacing.space2)
    .shadowGlass()
    .padding(.horizontal, Spacing.space3)
    .padding(.vertical, Spacing.space2)
    .disabled(!editor.isEditable)
    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
  }

  private var insertMenu: some View {
    Menu {
      ForEach(ChapterFormat.blocks, id: \.self) { format in
        Button {
          editor.apply(format)
        } label: {
          Label(title: { Text(format.label) }, icon: { Image(systemName: format.systemImage) })
        }
        .accessibilityIdentifier(ChapterAccessibilityID.editorInsert(format.rawValue))
      }
      .shadowMenuContent()
    } label: {
      Label(title: { Text("Insert", tableName: "Reader") }, icon: { Image(systemName: "plus") })
        .frame(minWidth: FormatButtonStyle.side, minHeight: FormatButtonStyle.side)
        .contentShape(Rectangle())
    }
    .menuStyle(.button)
    .menuIndicator(.hidden)
    .labelStyle(.iconOnly)
    .fixedSize()
    .accessibilityIdentifier(ChapterAccessibilityID.editorInsertMenu)
  }

  private func button(_ format: ChapterFormat) -> some View {
    Button {
      editor.apply(format)
    } label: {
      Label(title: { Text(format.label) }, icon: { Image(systemName: format.systemImage) })
    }
    .help(Text(format.label))
    .accessibilityIdentifier(ChapterAccessibilityID.editorFormat(format.rawValue))
  }
}

private struct FormatButtonStyle: ButtonStyle {
  #if os(macOS)
    static let side: CGFloat = 28
  #else
    static let side: CGFloat = 44
  #endif

  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .foregroundStyle(isEnabled ? ShadowColor.textPrimary : ShadowColor.textTertiary)
      .frame(minWidth: Self.side, minHeight: Self.side)
      .contentShape(Rectangle())
      .opacity(configuration.isPressed ? 0.5 : 1)
  }
}

extension ChapterFormat {
  var label: LocalizedStringResource {
    switch self {
    case .bold: LocalizedStringResource("Bold", table: "Reader")
    case .italic: LocalizedStringResource("Italic", table: "Reader")
    case .strikethrough: LocalizedStringResource("Strikethrough", table: "Reader")
    case .table: LocalizedStringResource("Table", table: "Reader")
    case .systemPanel: LocalizedStringResource("System Panel", table: "Reader")
    case .letter: LocalizedStringResource("Letter", table: "Reader")
    case .messages: LocalizedStringResource("Messages", table: "Reader")
    case .sceneBreak: LocalizedStringResource("Scene Break", table: "Reader")
    case .quote: LocalizedStringResource("Quote", table: "Reader")
    case .list: LocalizedStringResource("List", table: "Reader")
    case .footnote: LocalizedStringResource("Footnote", table: "Reader")
    case .authorsNote: LocalizedStringResource("Note to Readers", table: "Reader")
    }
  }

  var systemImage: String {
    switch self {
    case .bold: "bold"
    case .italic: "italic"
    case .strikethrough: "strikethrough"
    case .table: "tablecells"
    case .systemPanel: "rectangle.inset.filled"
    case .letter: "envelope"
    case .messages: "bubble.left.and.bubble.right"
    case .sceneBreak: "asterisk"
    case .quote: "text.quote"
    case .list: "list.bullet"
    case .footnote: "textformat.superscript"
    case .authorsNote: "note.text"
    }
  }

  fileprivate var shortcut: KeyboardShortcut? {
    switch self {
    case .bold: KeyboardShortcut("b", modifiers: .command)
    case .italic: KeyboardShortcut("i", modifiers: .command)
    case .strikethrough: KeyboardShortcut("x", modifiers: [.command, .shift])
    default: nil
    }
  }
}
