import FolioCore
import ShadowDesignSystem
import SwiftUI

/// A tag with its color and how many pages have it.
struct TagRowLabel: View {
  let tag: TagRecord
  let pageCount: Int

  var body: some View {
    HStack(spacing: Spacing.space2) {
      TagDot(color: tag.color)
      Text(verbatim: tag.name).shadowSidebarRowForeground(.textPrimary).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
      Text(pageCount, format: .number)
        .shadowFont(.footnote)
        .monospacedDigit()
        .shadowSidebarRowForeground(.textSecondary)
        .accessibilityLabel(Text("\(pageCount) pages", tableName: "Workspace"))
    }
    .frame(minHeight: ShadowDensity.current == .touch ? ShadowMetrics.rowTouch : ShadowMetrics.controlMacSm)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }
}

struct TagDot: View {
  let color: FolioColor

  var body: some View {
    Circle()
      .shadowSidebarRowForeground(FolioPalette.token(color))
      .frame(width: Spacing.space2, height: Spacing.space2)
      .frame(width: ShadowDensity.current == .touch ? Spacing.space6 : Spacing.space5)
      .accessibilityHidden(true)
  }
}
