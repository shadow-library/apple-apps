import FolioCore
import ShadowDesignSystem
import SwiftUI

/// Where the page is, each step a way there. What there is no room for waits in a menu.
struct PageBreadcrumb: View {
  let path: [PageSummary]
  @Environment(FolioWindowModel.self) private var window
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    ViewThatFits(in: .horizontal) {
      if path.count <= 4 { steps(path, hidden: []) }
      if path.count > 2, let first = path.first { steps([first] + path.suffix(1), hidden: Array(path.dropFirst().dropLast())) }
      steps(path.suffix(1), hidden: path.dropLast(), isTight: true)
    }
    .shadowFont(.footnote)
    .foregroundStyle(ShadowColor.textSecondary)
    .padding(.leading, -Spacing.space1)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text("Location", tableName: "Page"))
  }

  private func steps(_ shown: some Collection<PageSummary>, hidden: some Collection<PageSummary>, isTight: Bool = false) -> some View {
    HStack(spacing: Spacing.space1) {
      if isTight, !hidden.isEmpty {
        more(Array(hidden))
        separator
      }
      ForEach(Array(shown.enumerated()), id: \.element.id) { index, page in
        if index > 0 { separator }
        if index == 1, !isTight, !hidden.isEmpty {
          more(Array(hidden))
          separator
        }
        step(page)
      }
    }
  }

  private func step(_ page: PageSummary) -> some View {
    Button {
      window.navigator.open(.page(page.id))
    } label: {
      HStack(spacing: Spacing.space1) {
        PageIconView(icon: page.icon, variant: page.variant.known ?? .page, side: typeSize.isAccessibilitySize ? 24 : 14)
        Text(verbatim: PageTitle.shown(page)).lineLimit(1).truncationMode(.middle)
      }
      .padding(.horizontal, Spacing.space1)
      .frame(minHeight: Self.height)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .contextMenu { PageActionsMenu(page: page.id).shadowMenuContent() }
    .accessibilityIdentifier(PageAccessibilityID.breadcrumb(page.id))
  }

  private func more(_ hidden: [PageSummary]) -> some View {
    Menu {
      ForEach(hidden) { page in
        Button {
          window.navigator.open(.page(page.id))
        } label: {
          Text(verbatim: PageTitle.shown(page))
        }
        .accessibilityIdentifier(PageAccessibilityID.breadcrumb(page.id))
      }
      .shadowMenuContent()
    } label: {
      Label {
        Text("More pages above", tableName: "Page")
      } icon: {
        Image(systemName: "ellipsis")
      }
      .labelStyle(.iconOnly)
      .frame(minWidth: Self.height, minHeight: Self.height)
      .contentShape(Rectangle())
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize()
    .accessibilityIdentifier(PageAccessibilityID.breadcrumbMore)
  }

  private var separator: some View {
    Image(systemName: "chevron.forward").imageScale(.small).foregroundStyle(ShadowColor.textTertiary).accessibilityHidden(true)
  }

  private static var height: CGFloat { ShadowDensity.current == .touch ? ShadowMetrics.tapTarget : ShadowMetrics.controlMacSm }
}
