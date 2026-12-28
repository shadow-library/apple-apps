import ShadowDesignSystem
import SwiftUI

extension View {
  /// A plain button's label sits inside its touch padding, so beside flush content it looks indented; the padding hangs into the margin instead.
  func plainButtonAligned(to edge: HorizontalEdge) -> some View {
    padding(edge == .leading ? .leading : .trailing, -ShadowButtonMetrics(size: .medium).horizontalPadding)
  }

  func scrollsToPageEdges() -> some View {
    contentMargins(.horizontal, Spacing.space4, for: .scrollContent).padding(.horizontal, -Spacing.space4)
  }

  func tracksPageTitle(_ isShown: Binding<Bool>) -> some View {
    onGeometryChange(for: Bool.self) { proxy in
      proxy.frame(in: .scrollView).maxY > 0
    } action: {
      isShown.wrappedValue = $0
    }
  }

  @ViewBuilder
  func hidesBarTitle(while isPageTitleShown: Bool) -> some View {
    #if os(iOS)
      toolbar(removing: isPageTitleShown ? .title : nil)
    #else
      self
    #endif
  }
}

struct CancelableProgress<Progress: View>: View {
  let cancelTitle: Text
  let cancelIdentifier: String
  let cancel: () -> Void
  @ViewBuilder let progress: Progress

  var body: some View {
    HStack(alignment: .bottom, spacing: Spacing.space1) {
      progress
      Button(role: .cancel, action: cancel) {
        Label {
          cancelTitle
        } icon: {
          Image(systemName: "xmark.circle.fill")
        }
        .labelStyle(.iconOnly)
        .shadowFont(.title2)
        .foregroundStyle(ShadowColor.textSecondary)
        .frame(minWidth: ShadowMetrics.tapTarget, minHeight: ShadowMetrics.tapTarget, alignment: .trailing)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .alignmentGuide(.bottom) { $0[VerticalAlignment.center] + Spacing.space05 }
      .help(cancelTitle)
      .accessibilityIdentifier(cancelIdentifier)
    }
  }
}
