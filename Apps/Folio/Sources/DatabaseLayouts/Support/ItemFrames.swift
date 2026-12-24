import CoreGraphics
import ShadowDesignSystem
import SwiftUI

/// Where the loaded items of a lazy list stand in its content. Only what is near the viewport is known, which is all that a drop and a drag ask about.
@MainActor
final class ItemFrames<ID: Hashable> {
  private(set) var frames: [ID: CGRect] = [:]

  subscript(id: ID) -> CGRect? { frames[id] }

  func set(_ frame: CGRect, for id: ID) { frames[id] = frame }
  func remove(_ id: ID) { frames[id] = nil }

  /// The loaded items from top to bottom.
  var ordered: [(id: ID, frame: CGRect)] { frames.map { ($0.key, $0.value) }.sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) } }
}

nonisolated enum FrameSearch {
  /// The item a height falls on, and whether on its lower half. Above the first and below the last the nearest one answers.
  static func item(at y: CGFloat, in frames: [(id: some Hashable, frame: CGRect)]) -> (index: Int, isLowerHalf: Bool)? {
    guard !frames.isEmpty else { return nil }
    var (low, high) = (0, frames.count - 1)
    while low < high {
      let middle = (low + high) / 2
      if frames[middle].frame.maxY > y { high = middle } else { low = middle + 1 }
    }
    return (low, y > frames[low].frame.midY)
  }
}

extension View {
  /// Reports where an item of a lazy list stands in the space its content names, for as long as it is loaded.
  func reportsFrame<ID: Hashable & Sendable>(of id: ID, to frames: ItemFrames<ID>, in space: String) -> some View {
    onGeometryChange(for: CGRect.self) { $0.frame(in: .named(space)) } action: { frames.set($0, for: id) }
      .onDisappear { frames.remove(id) }
  }

  /// Follows where a scroll view stands. `action` runs for each change.
  func tracksScroll(_ axis: ReadingAxis, _ action: @escaping (ScrollPlace) -> Void) -> some View {
    onScrollGeometryChange(for: ScrollPlace.self) { geometry in
      let insets = geometry.contentInsets
      let viewport = CGSize(
        width: max(geometry.containerSize.width - insets.leading - insets.trailing, 0), height: max(geometry.containerSize.height - insets.top - insets.bottom, 0))
      let across = axis.offset(geometry.contentOffset.x + insets.leading, content: geometry.contentSize.width, viewport: viewport.width)
      return ScrollPlace(offset: CGPoint(x: across, y: geometry.contentOffset.y + insets.top), viewport: viewport, content: geometry.contentSize)
    } action: { _, place in
      action(place)
    }
  }

  /// Keeps a view at the leading edge of the scroll view it is in, on top of what passes under it.
  func pinnedToLeadingEdge(_ direction: LayoutDirection) -> some View {
    visualEffect { content, proxy in
      let shown = proxy.bounds(of: .scrollView)
      let hidden = direction == .rightToLeft ? shown.map { proxy.size.width - $0.maxX } : shown?.minX
      return content.offset(x: max(hidden ?? 0, 0))
    }
    .zIndex(1)
  }
}

extension View {
  /// Moves a view away from the leading edge. `offset` by itself always counts to the right.
  func leadingOffset(x: CGFloat, y: CGFloat = 0, _ direction: LayoutDirection) -> some View { offset(x: direction == .rightToLeft ? -x : x, y: y) }
}

/// The line that marks where something dragged would go, in the content of a scroll view. Its frame counts from the left, as the frames of views do.
struct DropLine: View {
  let frame: CGRect

  var body: some View {
    Color.clear
      .overlay(alignment: .topLeading) { ShadowColor.accent.frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY) }
      .environment(\.layoutDirection, .leftToRight)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }
}

extension ScrollPosition {
  /// To a distance from the leading edge and from the top.
  mutating func scroll(to point: CGPoint, _ place: ScrollPlace, _ axis: ReadingAxis) {
    scrollTo(point: CGPoint(x: axis.offset(point.x, content: place.content.width, viewport: place.viewport.width), y: point.y))
  }
}
