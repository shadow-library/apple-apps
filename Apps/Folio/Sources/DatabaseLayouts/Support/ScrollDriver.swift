import CoreGraphics
import Observation
import SwiftUI

/// Where a layout is scrolled to, and what moves it: the keyboard bringing a cell into view, or a drag resting near an edge. Points are counted from the leading edge.
@MainActor
@Observable
final class ScrollDriver {
  var position = ScrollPosition()
  /// Changes with every frame of a scroll, so no view may read it while it draws.
  @ObservationIgnored fileprivate(set) var place = ScrollPlace()
  @ObservationIgnored fileprivate(set) var axis = ReadingAxis(isReversed: false)
  @ObservationIgnored private let edges = EdgeScroller()

  /// What of the content lies under a point of the viewport, the point as gestures and drops give it.
  func content(at point: CGPoint) -> CGPoint { place.content(at: viewport(point)) }

  /// The same counted from the left, as the frames of views are.
  func frame(at point: CGPoint) -> CGPoint {
    CGPoint(x: axis.offset(place.offset.x, content: place.content.width, viewport: place.viewport.width) + point.x, y: place.offset.y + point.y)
  }

  /// How far a frame of the content starts from the leading edge.
  func leading(of frame: CGRect) -> CGFloat { axis.isReversed ? place.content.width - frame.maxX : frame.minX }

  func viewport(_ point: CGPoint) -> CGPoint { CGPoint(x: axis.leading(point.x, in: place.viewport.width), y: point.y) }

  func scroll(to point: CGPoint) { position.scroll(to: point, place, axis) }

  /// Scrolls across content that has just been given another width, which the scroll view has not told yet.
  func scroll(to x: CGFloat, width: CGFloat, viewport: CGFloat, _ direction: LayoutDirection) {
    axis = ReadingAxis(isReversed: direction == .rightToLeft)
    var next = place
    next.content.width = width
    next.viewport.width = viewport
    position.scroll(to: CGPoint(x: x, y: place.offset.y), next, axis)
  }

  /// Scrolls no further than it takes to show a part of the content. `covered` is what bars and pinned columns hide of the viewport.
  func reveal(_ frame: CGRect, covered: EdgeInsets = EdgeInsets()) {
    let across = ScrollPlace.reveal(frame.minX...frame.maxX, offset: place.offset.x, viewport: place.viewport.width, start: covered.leading, end: covered.trailing)
    let down = ScrollPlace.reveal(frame.minY...frame.maxY, offset: place.offset.y, viewport: place.viewport.height, start: covered.top, end: covered.bottom)
    guard across != nil || down != nil else { return }
    scroll(to: CGPoint(x: across ?? place.offset.x, y: down ?? place.offset.y))
  }

  /// Keeps scrolling while a drag stays near an edge. `moved` runs after each step, since what lies under the pointer has changed.
  func follow(_ point: CGPoint, _ axes: Axis.Set, covered: EdgeInsets = EdgeInsets(), _ moved: @escaping @MainActor () -> Void) {
    let point = viewport(point)
    let edge = EdgeScroll()
    let velocity = CGVector(
      dx: axes.contains(.horizontal) ? edge.velocity(at: point.x - covered.leading, in: place.viewport.width - covered.leading - covered.trailing) : 0,
      dy: axes.contains(.vertical) ? edge.velocity(at: point.y - covered.top, in: place.viewport.height - covered.top - covered.bottom) : 0)
    edges.run(velocity) { [weak self] distance in
      guard let self, let next = place.moved(by: distance) else { return false }
      scroll(to: next)
      moved()
      return true
    }
  }

  func stop() { edges.stop() }
}

extension View {
  /// Lets a driver move this scroll view and learn where it stands.
  func driven(by driver: ScrollDriver, _ direction: LayoutDirection, _ changed: @escaping (ScrollPlace) -> Void = { _ in }) -> some View {
    @Bindable var driver = driver
    let axis = ReadingAxis(isReversed: direction == .rightToLeft)
    return scrollPosition($driver.position)
      .tracksScroll(axis) { place in
        driver.place = place
        changed(place)
      }
      .onChange(of: axis, initial: true) { driver.axis = axis }
      .onDisappear { driver.stop() }
  }
}
