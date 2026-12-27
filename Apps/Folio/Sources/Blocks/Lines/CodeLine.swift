import FolioCore
import ShadowDesignSystem
import SwiftUI

/// Code in one plain, monospaced text, with its language and a way to copy it. Long lines wrap or scroll sideways.
struct CodeLine: View {
  let context: BlockContext
  let block: BlockModel
  @Binding var hasCaret: Bool

  private var shown: Block { block.block }
  private var id: BlockID { block.id }

  var body: some View {
    let style = context.style(of: shown, at: .text(id), hasCaret: hasCaret)
    VStack(alignment: .leading, spacing: Spacing.space1) {
      CodeWell(code: shown.text.plain, style: style, wraps: shown.attributes.wrapsLines) {
        BlockWords(context: context, block: block, place: .text(id), style: style, label: Text("Code", tableName: "Blocks")) { hasCaret = $0 }
      }
      HStack(spacing: Spacing.space2) {
        languageMenu
        Spacer(minLength: 0)
        Button {
          BlockPasteboard.put(code: shown.text.plain)
          context.surface.window?.say(LocalizedStringResource("Code copied", table: "Blocks"), systemImage: "doc.on.doc")
        } label: {
          Label {
            Text("Copy Code", tableName: "Blocks")
          } icon: {
            Image(systemName: "doc.on.doc")
          }
          .modifier(QuietControl())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(BlocksAccessibilityID.part(.copy, id))
      }
    }
  }

  @ViewBuilder
  private var languageMenu: some View {
    let name = CodeLanguages.name(of: shown.attributes.language)
    if context.isEditable {
      Menu {
        LanguageChoices(context: context, id: id, language: shown.attributes.language).shadowMenuContent()
      } label: {
        HStack(spacing: Spacing.space1) {
          Text(verbatim: name)
          Image(systemName: "chevron.up.chevron.down").imageScale(.small).accessibilityHidden(true)
        }
        .modifier(QuietControl())
      }
      .menuStyle(.button)
      .buttonStyle(.plain)
      .menuIndicator(.hidden)
      .fixedSize()
      .accessibilityLabel(Text("Language", tableName: "Blocks"))
      .accessibilityValue(Text(verbatim: name))
      .accessibilityIdentifier(BlocksAccessibilityID.part(.language, id))
    } else {
      Text(verbatim: name).modifier(QuietControl())
    }
  }
}

/// Small words below a block that do something, as large to the touch as the platform asks for.
struct QuietControl: ViewModifier {
  func body(content: Content) -> some View {
    content.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      .frame(minHeight: IconButton.side)
      .contentShape(Rectangle())
  }
}

struct LanguageChoices: View {
  let context: BlockContext
  let id: BlockID
  let language: String?

  var body: some View {
    choice(nil)
    Divider()
    ForEach(CodeLanguages.all) { choice($0.id) }
  }

  private func choice(_ language: String?) -> some View {
    ShadowMenuChoice(isSelected: (self.language?.lowercased() ?? "") == (language ?? ""), identifier: BlocksAccessibilityID.menu("language-\(language ?? "plain")")) {
      context.perform { $0.updateAttributes(of: [id]) { $0.language = language } }
    } title: {
      Text(verbatim: CodeLanguages.name(of: language))
    }
  }
}

/// The field behind code, in the editor and in previews. Code always runs from left to right.
struct CodeWell<Content: View>: View {
  let code: String
  let style: BlockTextStyle
  let wraps: Bool
  @ViewBuilder let content: Content
  @State private var available: CGFloat = 0
  @State private var longest: CGFloat = 0

  var body: some View {
    Group {
      if wraps {
        content.frame(maxWidth: .infinity, alignment: .leading).padding(BlockMeasure.codePadding)
      } else {
        ScrollView(.horizontal) {
          content.frame(width: max(longest + Self.room, available - BlockMeasure.codePadding * 2), alignment: .leading).padding(BlockMeasure.codePadding)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { available = $0 }
        .background(alignment: .topLeading) { ruler }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(ShadowColor.surfaceWell, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    .environment(\.layoutDirection, .leftToRight)
  }

  /// The longest line, unseen: a text view takes the width it is given, so what the code needs is measured here.
  private var ruler: some View {
    BlockTextLabel(text: RichText(CodeLines.longest(of: code)), style: style).lineLimit(1).fixedSize().hidden().accessibilityHidden(true)
      .onGeometryChange(for: CGFloat.self, of: \.size.width) { longest = $0 }
  }

  /// For the next few letters, which are typed before the line is measured again.
  private static var room: CGFloat { 48 }
}
