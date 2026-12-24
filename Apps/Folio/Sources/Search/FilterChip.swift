import ShadowDesignSystem
import SwiftUI

/// How every filter of the search looks, whether it opens a menu or is switched on. One that narrows the search is tinted, and its words say so too.
struct FilterChip: View {
  let title: Text
  var systemImage: String?
  var isActive = false
  var opensMenu = true
  @Environment(\.colorSchemeContrast) private var contrast
  @ScaledMetric(relativeTo: .subheadline) private var scale = 1

  var body: some View {
    HStack(spacing: Spacing.space1) {
      if let systemImage { Image(systemName: systemImage).imageScale(.small).accessibilityHidden(true) }
      WidthLimit(maximum: 180 * scale) { title.lineLimit(1) }
      if opensMenu {
        Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(isActive ? ShadowColor.accentText : ShadowColor.textSecondary).accessibilityHidden(true)
      }
    }
    .shadowFont(.subheadline)
    .foregroundStyle(isActive ? ShadowColor.accentText : ShadowColor.textPrimary)
    .padding(.horizontal, Spacing.space3)
    .frame(minHeight: ShadowMetrics.control(.small) * scale)
    .background(isActive ? ShadowColor.accentSoft : ShadowColor.surfaceCard, in: Capsule())
    .overlay { Capsule().strokeBorder(border, lineWidth: 1) }
    .frame(minHeight: ShadowDensity.current == .touch ? ShadowMetrics.tapTarget : nil)
    .contentShape(Rectangle())
  }

  private var border: Color {
    if isActive { return contrast == .increased ? ShadowColor.accentText : ShadowColor.accentSoft }
    return contrast == .increased ? ShadowColor.borderStrong : ShadowColor.borderDefault
  }
}

/// As wide as its words, up to a limit: in a row that scrolls sideways nothing else would cut a long page name.
private struct WidthLimit: Layout {
  let maximum: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    subviews.first?.sizeThatFits(ProposedViewSize(width: min(proposal.width ?? maximum, maximum), height: proposal.height)) ?? .zero
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
  }
}

/// A filter that is on or off.
struct FilterToggle: View {
  let title: Text
  let identifier: String
  @Binding var isOn: Bool

  var body: some View {
    Button {
      isOn.toggle()
    } label: {
      FilterChip(title: title, systemImage: isOn ? "checkmark" : nil, isActive: isOn, opensMenu: false)
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isOn ? [.isToggle, .isSelected] : .isToggle)
    .accessibilityIdentifier(identifier)
  }
}

extension View {
  /// Several choices in one go; the menus of a Mac close with each.
  func staysOpenOnTouch() -> some View {
    #if os(iOS)
      menuActionDismissBehavior(.disabled)
    #else
      self
    #endif
  }

  /// Draws a menu as its label is, without the platform's own button around it.
  func filterMenu() -> some View { menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize() }
}
