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
    VStack(alignment: .leading, spacing: Spacing.space1) {
      CodeWell(wraps: shown.attributes.wrapsLines) {
        BlockWords(
          context: context, block: block, place: .text(id), style: context.style(of: shown, at: .text(id), hasCaret: hasCaret), label: Text("Code", tableName: "Blocks")
        ) { hasCaret = $0 }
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
        LanguageChoices(context: context, id: id, language: shown.attributes.language)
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
      context.model.perform { $0.updateAttributes(of: [id]) { $0.language = language } }
    } title: {
      Text(verbatim: CodeLanguages.name(of: language))
    }
  }
}

/// The field behind code, in the editor and in previews. Code always runs from left to right.
struct CodeWell<Content: View>: View {
  let wraps: Bool
  @ViewBuilder let content: Content

  var body: some View {
    Group {
      if wraps {
        content.frame(maxWidth: .infinity, alignment: .leading).padding(BlockMeasure.codePadding)
      } else {
        ScrollView(.horizontal) {
          content.fixedSize(horizontal: true, vertical: false).frame(minWidth: Self.narrowest, alignment: .leading).padding(BlockMeasure.codePadding)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(ShadowColor.surfaceWell, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    .environment(\.layoutDirection, .leftToRight)
  }

  private static var narrowest: CGFloat { 240 }
}
