import SwiftUI

/// Buttons side by side while every label fits on its line, otherwise one under the other: a squeezed button breaks its word in the middle.
public struct ShadowButtonRow: Layout {
  private let spacing: CGFloat
  private let fillsWidth: Bool

  public init(spacing: CGFloat = Spacing.space3, fillsWidth: Bool = false) {
    self.spacing = spacing
    self.fillsWidth = fillsWidth
  }

  nonisolated static func fits(widths: [CGFloat], spacing: CGFloat, fillsWidth: Bool, in available: CGFloat) -> Bool {
    let gaps = spacing * CGFloat(max(widths.count - 1, 0))
    let needed = fillsWidth ? (widths.max() ?? 0) * CGFloat(widths.count) : widths.reduce(0, +)
    return needed + gaps <= available + 0.5
  }

  public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let frames = frames(for: subviews, width: proposal.width)
    return CGSize(width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
  }

  public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    for (subview, frame) in zip(subviews, frames(for: subviews, width: bounds.width)) {
      subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
    }
  }

  private func frames(for subviews: Subviews, width: CGFloat?) -> [CGRect] {
    let ideals = subviews.map { $0.sizeThatFits(.unspecified) }
    let available = width ?? .infinity
    let isRow = Self.fits(widths: ideals.map(\.width), spacing: spacing, fillsWidth: fillsWidth, in: available)
    return isRow ? row(ideals, available: available) : stack(subviews, ideals: ideals, available: available)
  }

  private func row(_ ideals: [CGSize], available: CGFloat) -> [CGRect] {
    let height = ideals.map(\.height).max() ?? 0
    let share = (available - spacing * CGFloat(max(ideals.count - 1, 0))) / CGFloat(max(ideals.count, 1))
    var x: CGFloat = 0
    return ideals.map { ideal in
      let size = CGSize(width: fillsWidth && share.isFinite ? share : ideal.width, height: ideal.height)
      defer { x += size.width + spacing }
      return CGRect(origin: CGPoint(x: x, y: (height - size.height) / 2), size: size)
    }
  }

  private func stack(_ subviews: Subviews, ideals: [CGSize], available: CGFloat) -> [CGRect] {
    var y: CGFloat = 0
    return zip(subviews, ideals).map { subview, ideal in
      let width = fillsWidth ? available : min(ideal.width, available)
      let height = subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
      defer { y += height + spacing }
      return CGRect(x: 0, y: y, width: width, height: height)
    }
  }
}
