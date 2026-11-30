import ShadowDesignSystem
import SwiftUI

struct TodayColumnsLayout: Layout {
  static let minimumMainColumn: CGFloat = 420
  static let besideWidth = minimumMainColumn + Spacing.space5 + ShadowMetrics.inspector

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width ?? Self.besideWidth
    return CGSize(width: width, height: height(width: width, subviews: subviews))
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    guard let main = subviews.first else { return }
    let rail = subviews.dropFirst().first
    guard bounds.width >= Self.besideWidth, let rail else {
      let height = main.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
      main.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: height))
      guard let rail else { return }
      rail.place(
        at: CGPoint(x: bounds.minX, y: bounds.minY + height + Spacing.space4), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: nil))
      return
    }
    let mainWidth = min(ShadowMetrics.readableWidth, bounds.width - Spacing.space5 - ShadowMetrics.inspector)
    let originX = bounds.minX + (bounds.width - mainWidth - Spacing.space5 - ShadowMetrics.inspector) / 2
    main.place(at: CGPoint(x: originX, y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(width: mainWidth, height: nil))
    rail.place(
      at: CGPoint(x: originX + mainWidth + Spacing.space5, y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(width: ShadowMetrics.inspector, height: nil))
  }

  private func height(width: CGFloat, subviews: Subviews) -> CGFloat {
    guard let main = subviews.first else { return 0 }
    let rail = subviews.dropFirst().first
    guard width >= Self.besideWidth, let rail else {
      let mainHeight = main.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
      guard let rail else { return mainHeight }
      return mainHeight + Spacing.space4 + rail.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
    }
    let mainWidth = min(ShadowMetrics.readableWidth, width - Spacing.space5 - ShadowMetrics.inspector)
    let mainHeight = main.sizeThatFits(ProposedViewSize(width: mainWidth, height: nil)).height
    let railHeight = rail.sizeThatFits(ProposedViewSize(width: ShadowMetrics.inspector, height: nil)).height
    return max(mainHeight, railHeight)
  }
}
