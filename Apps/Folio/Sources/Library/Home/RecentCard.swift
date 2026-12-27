import FolioCore
import Foundation
import ShadowDesignSystem
import SwiftUI

/// A page as a card: its cover, its icon and title, and when it was opened or edited.
struct RecentCard: View {
  let page: RecentPage
  var cover: PageCover?
  var width: CGFloat? = RecentCard.width
  let identifier: String
  let open: () -> Void
  @ScaledMetric(relativeTo: .body) private var iconSide: CGFloat = Spacing.space6
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    Button(action: open) {
      VStack(alignment: .leading, spacing: 0) {
        CoverBand(cover: cover).frame(height: Spacing.space10)
        VStack(alignment: .leading, spacing: Spacing.space1) {
          PageIconView(icon: page.page.icon, variant: page.page.variant.known ?? .page, side: iconSide)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, -iconSide / 2)
          PageWords.text(page.page)
            .shadowFont(.subheadline)
            .foregroundStyle(ShadowColor.textPrimary)
            .lineLimit(2, reservesSpace: true)
            .multilineTextAlignment(.leading)
          RelativeTimeText(time: page.time).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary).lineLimit(1)
        }
        .padding([.horizontal, .bottom], Spacing.space3)
      }
      .frame(width: width.map { typeSize.isAccessibilitySize ? $0 * Self.largeTypeScale : $0 }, alignment: .leading)
      .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
      .clipShape(RoundedRectangle(cornerRadius: Radius.xl, style: .continuous))
      .shadowCard()
      .contentShape(RoundedRectangle(cornerRadius: Radius.xl, style: .continuous))
    }
    .buttonStyle(DragSourceButtonStyle { $0.buttonStyle(.plain) })
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
    .accessibilityIdentifier(identifier)
    .contextMenu { PageActionsMenu(page: page.id, known: page.page).shadowMenuContent() }
    .onDrag { PageDrag.begin(page.page) }
  }

  static let width: CGFloat = 168
  static let largeTypeScale = 1.6
}

/// The band of a page's cover, or the quiet ground of a card without one.
struct CoverBand: View {
  let cover: PageCover?

  var body: some View {
    GeometryReader { area in
      switch cover {
      case .color(let color): FolioPalette.cover(color).ground.color
      case .image(let file, let offset): picture(file, offset: CGFloat(offset) / 1000, in: area.size)
      case nil: ShadowColor.surfaceWell
      }
    }
    .clipped()
    .accessibilityHidden(true)
  }

  /// The picture fills the width; the offset says how far down it the band sits.
  private func picture(_ file: FileReference, offset: CGFloat, in size: CGSize) -> some View {
    let height =
      if let width = file.width, let height = file.height, width > 0 { max(size.width * CGFloat(height) / CGFloat(width), size.height) } else { size.height }
    return AttachmentImage(file: file, side: max(size.width, height), fill: true)
      .frame(width: size.width, height: height)
      .offset(y: -(height - size.height) * offset)
      .frame(width: size.width, height: size.height, alignment: .top)
  }
}

/// How long ago something was, kept true while it is on screen.
struct RelativeTimeText: View {
  /// In milliseconds.
  let time: Int64

  var body: some View {
    TimelineView(.everyMinute) { context in
      Text(verbatim: ShadowRelativeTime.string(for: Date(timeIntervalSince1970: TimeInterval(time) / 1000), now: context.date))
    }
  }
}
