import FolioCore
import ShadowDesignSystem
import SwiftUI

/// The lines of the menu at the caret. The text keeps the keyboard; the pointer and a finger choose here.
struct CaretMenuView: View {
  let menu: CaretMenu
  let maximumHeight: CGFloat
  let choose: (CaretMenuItem) -> Void
  @State private var contentHeight: CGFloat?

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          ForEach(menu.sections) { section in
            if let title = section.title { header(title) }
            ForEach(section.items) { item in
              CaretMenuRow(item: item, isHighlighted: menu.highlight.id == item.id) { choose(item) }
                .onHover { if $0 { menu.point(at: item.id) } }
                .id(item.id)
            }
          }
        }
        .padding(Spacing.space1)
        .onGeometryChange(for: CGFloat.self) {
          $0.size.height
        } action: {
          contentHeight = $0
        }
      }
      .scrollBounceBehavior(.basedOnSize)
      .frame(width: Self.width, height: min(contentHeight ?? maximumHeight, maximumHeight))
      .onChange(of: menu.moves) { if let id = menu.highlight.id { proxy.scrollTo(id) } }
      .onChange(of: menu.query) { if let id = menu.sections.first?.items.first?.id { proxy.scrollTo(id, anchor: .bottom) } }
    }
    .shadowGlass(.dense, in: RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(menu.kind == .command ? Text("Blocks", tableName: "TextBlock") : Text("Mentions", tableName: "TextBlock"))
  }

  private func header(_ title: String) -> some View {
    Text(verbatim: title)
      .shadowFont(.caption)
      .foregroundStyle(ShadowColor.textSecondary)
      .padding(.horizontal, Spacing.space2)
      .padding(.top, Spacing.space2)
      .padding(.bottom, Spacing.space1)
      .accessibilityAddTraits(.isHeader)
  }

  static let width: CGFloat = 296
  private static var radius: CGFloat { ShadowDensity.current == .touch ? Radius.section : Radius.xl }
}

private struct CaretMenuRow: View {
  let item: CaretMenuItem
  let isHighlighted: Bool
  let choose: () -> Void

  var body: some View {
    Button(action: choose) {
      HStack(spacing: Spacing.space2) {
        icon
          .frame(width: Spacing.space6)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 0) {
          Text(verbatim: item.title).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary).lineLimit(1)
          if let detail = item.detail {
            Text(verbatim: detail).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary).lineLimit(1).truncationMode(.head)
          }
        }
        Spacer(minLength: Spacing.space2)
        if let hint = item.hint {
          Text(verbatim: hint).shadowFont(.caption).monospaced().foregroundStyle(ShadowColor.textSecondary).accessibilityHidden(true)
        }
      }
      .padding(.horizontal, Spacing.space2)
      .padding(.vertical, Spacing.space1)
      .frame(maxWidth: .infinity, minHeight: ShadowDensity.current == .touch ? ShadowMetrics.tapTarget : ShadowMetrics.controlMacLg, alignment: .leading)
      .background(isHighlighted ? ShadowColor.accentSoft : .clear, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    .accessibilityIdentifier(TextBlockAccessibilityID.menuRow(item.id))
  }

  @ViewBuilder
  private var icon: some View {
    switch item.icon {
    case .emoji(let emoji): Text(verbatim: emoji)
    case .symbol(let name, let color): Image(systemName: name).foregroundStyle(color.map { FolioPalette.hue($0) } ?? ShadowColor.textSecondary)
    case .picture(let picture): Image(decorative: picture.image, scale: 1).resizable().scaledToFit().frame(width: Spacing.space5, height: Spacing.space5)
    }
  }
}
