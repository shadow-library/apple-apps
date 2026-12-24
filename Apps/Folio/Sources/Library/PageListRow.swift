import FolioCore
import ShadowDesignSystem
import SwiftUI

/// A page in a list: its title, where it is, and when it was opened or edited.
struct PageListRow: View {
  let page: RecentPage
  let identifier: String
  let open: () -> Void
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let isStacked = typeSize.isAccessibilitySize
    Button(action: open) {
      HStack(spacing: Spacing.space3) {
        PageIconView(icon: page.page.icon, variant: page.page.variant.known ?? .page, side: Spacing.space6)
        VStack(alignment: .leading, spacing: Spacing.space05) {
          PageWords.text(page.page).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary).lineLimit(isStacked ? 3 : 1)
          Text(verbatim: PageWords.path(page.path)).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).lineLimit(1).truncationMode(.middle)
          if isStacked { time }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if !isStacked { time }
      }
      .padding(.vertical, Spacing.space1)
      .frame(minHeight: ShadowMetrics.rowTouch)
      .contentShape(Rectangle())
    }
    .buttonStyle(DragSourceButtonStyle { $0.buttonStyle(.plain) })
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
    .accessibilityIdentifier(identifier)
    .onDrag { PageDrag.begin(page.page) }
  }

  private var time: some View { RelativeTimeText(time: page.time).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary) }
}
