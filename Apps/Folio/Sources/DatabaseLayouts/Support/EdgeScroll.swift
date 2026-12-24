import CoreGraphics
import Foundation

/// How fast a list scrolls by itself while something is dragged near one of its edges.
nonisolated struct EdgeScroll: Equatable {
  /// How close to an edge it starts, in points.
  var zone: CGFloat = 52
  /// At the very edge, in points for each second.
  var speed: CGFloat = 1000

  /// Negative toward the start, positive toward the end, and faster the nearer the edge is. A short list keeps a calm middle.
  func velocity(at position: CGFloat, in length: CGFloat) -> CGFloat {
    let zone = min(zone, length / 4)
    guard zone > 0 else { return 0 }
    if position < zone { return -speed * min((zone - position) / zone, 1) }
    if position > length - zone { return speed * min((position - length + zone) / zone, 1) }
    return 0
  }
}

/// Keeps a list moving while a drag rests near its edge, since a pointer that stands still sends nothing.
@MainActor
final class EdgeScroller {
  private var velocity = CGVector.zero
  /// The latest one, since each carries the point where the drag is.
  private var step: (@MainActor (CGSize) -> Bool)?
  private var running: Task<Void, Never>?

  /// `step` moves the list by a distance and says whether there was any way left to go.
  func run(_ velocity: CGVector, _ step: @escaping @MainActor (CGSize) -> Bool) {
    self.velocity = velocity
    self.step = step
    guard velocity != .zero else { return stop() }
    guard running == nil else { return }
    running = Task { [weak self] in
      var last = ContinuousClock.now
      while !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(16))
        guard !Task.isCancelled, let velocity = self?.velocity, velocity != .zero, let step = self?.step else { return }
        let now = ContinuousClock.now
        let seconds = min((now - last) / .seconds(1), 0.1)
        last = now
        guard step(CGSize(width: velocity.dx * seconds, height: velocity.dy * seconds)) else {
          self?.stop()
          return
        }
      }
    }
  }

  func stop() {
    velocity = .zero
    step = nil
    running?.cancel()
    running = nil
  }
}

/// Where a scroll view stands. Positions across are counted from the leading edge, whichever way the owner reads.
nonisolated struct ScrollPlace: Equatable {
  var offset = CGPoint.zero
  var viewport = CGSize.zero
  var content = CGSize.zero

  /// What of the content a point of the viewport lies on.
  func content(at point: CGPoint) -> CGPoint { CGPoint(x: offset.x + point.x, y: offset.y + point.y) }

  /// The offset after moving on, kept within the content; nil when it stays where it is.
  func moved(by distance: CGSize) -> CGPoint? {
    let moved = CGPoint(
      x: min(max(offset.x + distance.width, 0), max(content.width - viewport.width, 0)), y: min(max(offset.y + distance.height, 0), max(content.height - viewport.height, 0)))
    return abs(moved.x - offset.x) < 0.5 && abs(moved.y - offset.y) < 0.5 ? nil : moved
  }

  /// The least scrolling that shows a stretch of the content between the parts of the viewport that `start` and `end` cover; nil when it shows already.
  static func reveal(_ stretch: ClosedRange<CGFloat>, offset: CGFloat, viewport: CGFloat, start: CGFloat = 0, end: CGFloat = 0) -> CGFloat? {
    let (first, last) = (offset + start, offset + viewport - end)
    if stretch.lowerBound < first - 0.5 || stretch.upperBound - stretch.lowerBound > last - first { return changed(max(stretch.lowerBound - start, 0), from: offset) }
    if stretch.upperBound > last + 0.5 { return changed(max(stretch.upperBound - viewport + end, 0), from: offset) }
    return nil
  }

  private static func changed(_ new: CGFloat, from old: CGFloat) -> CGFloat? { abs(new - old) < 0.5 ? nil : new }
}

/// Turns positions across a view into distances from its leading edge and back. Gestures and scroll views count from the left; layout counts from the leading edge.
nonisolated struct ReadingAxis: Hashable {
  let isReversed: Bool

  func leading(_ x: CGFloat, in width: CGFloat) -> CGFloat { isReversed ? width - x : x }
  func distance(_ x: CGFloat) -> CGFloat { isReversed ? -x : x }

  func offset(_ x: CGFloat, content: CGFloat, viewport: CGFloat) -> CGFloat { isReversed ? max(content - viewport, 0) - x : x }
}
