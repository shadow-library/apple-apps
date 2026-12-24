import ShadowDesignSystem
import SwiftUI

/// A page of the first start: what it is about, its content, and the way on, held at the bottom of the window where there is room.
struct OnboardingPage<Content: View, Actions: View>: View {
  let systemImage: String
  let title: Text
  let message: Text
  let identifier: String
  @ViewBuilder let content: Content
  @ViewBuilder let actions: Actions
  @ScaledMetric(relativeTo: .largeTitle) private var symbolSide = ShadowMetrics.tapTarget
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.verticalSizeClass) private var height

  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: Spacing.space6) {
          VStack(alignment: .leading, spacing: Spacing.space3) {
            Image(systemName: systemImage)
              .resizable()
              .aspectRatio(contentMode: .fit)
              .frame(width: symbolSide, height: symbolSide, alignment: .leading)
              .foregroundStyle(ShadowColor.accentText)
              .accessibilityHidden(true)
            title
              .shadowFont(.title)
              .foregroundStyle(ShadowColor.textPrimary)
              .accessibilityAddTraits(.isHeader)
              .accessibilityIdentifier(identifier)
            message.shadowFont(.body).foregroundStyle(ShadowColor.textSecondary)
          }
          .fixedSize(horizontal: false, vertical: true)
          content
          if scrollsActions { ways.padding(.top, Spacing.space2) }
        }
        .padding(.horizontal, Spacing.space6)
        .padding(.top, Spacing.space10)
        .padding(.bottom, Spacing.space6)
        .frame(maxWidth: ShadowMetrics.readableWidth, alignment: .leading)
        .frame(maxWidth: .infinity)
      }
      .scrollBounceBehavior(.basedOnSize)
      // Below the scroll view rather than in an inset, where the Mac's accessibility hit test does not find it.
      if !scrollsActions {
        ways
          .padding(.horizontal, Spacing.space6)
          .padding(.vertical, Spacing.space4)
          .frame(maxWidth: .infinity)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .background(ShadowColor.surfaceApp)
  }

  private var ways: some View {
    VStack(spacing: Spacing.space3) { actions }
      .controlSize(.large)
      .shadowActionWidth()
  }

  /// With very large text and on an iPhone on its side the actions alone would fill the window.
  private var scrollsActions: Bool { typeSize.isAccessibilitySize || height == .compact }
}
