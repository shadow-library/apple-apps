import ReaderCore
import ShadowDesignSystem
import SwiftUI

nonisolated struct ChapterPull: Equatable, Sendable {
  let edge: VerticalEdge
  let distance: CGFloat
  let threshold: CGFloat

  var progress: Double { min(1, distance / threshold) }
  var isReady: Bool { distance >= threshold }

  /// How far the page must be held past its edge. The page gives way ever more slowly there, so this takes a finger almost a third of the screen.
  static func threshold(height: CGFloat) -> CGFloat { min(120, height * 0.15) }
}

/// Only a drag that starts at the edge can pull, so reading on past the end of a chapter with one long drag never leaves it.
nonisolated struct ChapterPullTracker: Sendable {
  static let startSlop: CGFloat = 24

  private var edges: Set<VerticalEdge> = []
  private var threshold: CGFloat = 0

  var isTracking: Bool { !edges.isEmpty }

  /// The distances are how much text is left above and below the view; they are negative while the page is held past that edge.
  mutating func began(above: CGFloat, below: CGFloat, height: CGFloat, allowed: Set<VerticalEdge>) {
    threshold = ChapterPull.threshold(height: height)
    edges = allowed.filter { ($0 == .top ? above : below) <= Self.startSlop }
  }

  func pull(above: CGFloat, below: CGFloat) -> ChapterPull? {
    if above < 0, edges.contains(.top) { return ChapterPull(edge: .top, distance: -above, threshold: threshold) }
    if below < 0, edges.contains(.bottom) { return ChapterPull(edge: .bottom, distance: -below, threshold: threshold) }
    return nil
  }

  mutating func ended() {
    edges = []
  }
}

/// Changes on every frame of a drag, so only the hint reads it and the text view is left alone.
@Observable
final class ChapterPullState {
  var pull: ChapterPull?
  var textBelow = CGFloat.infinity
}

/// Stands in the room left after a chapter's text and scrolls in with it. The hint for the previous chapter shows only during a pull.
struct ChapterPullHint: View {
  nonisolated static let height: CGFloat = 96

  let state: ChapterPullState
  let previous: ReaderChapterInfo?
  let next: ReaderChapterInfo?
  let palette: ReaderPalette
  let insets: CGSize
  let clearance: CGFloat
  let goToNext: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    ZStack {
      if let previous, let pull = state.pull, pull.edge == .top {
        hint(.top, isReady: pull.isReady, chapter: previous)
          .opacity(max(0, pull.progress * 2 - 1))
          .padding(.top, clearance)
          .frame(maxHeight: .infinity, alignment: .top)
          .accessibilityHidden(true)
      }
      if let next, state.textBelow < Self.height {
        hint(.bottom, isReady: state.pull?.edge == .bottom && state.pull?.isReady == true, chapter: next)
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(Text("Next: \(ReaderText.chapterName(next))", tableName: "Reader"))
          .accessibilityAddTraits(.isButton)
          .accessibilityAction(.default, goToNext)
          .accessibilityIdentifier(ReaderAccessibilityID.nextChapterEnd)
          .padding(.bottom, insets.height)
          .offset(y: max(0, state.textBelow))
          .frame(maxHeight: .infinity, alignment: .bottom)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .allowsHitTesting(false)
    .sensoryFeedback(.impact, trigger: state.pull?.isReady == true) { _, isReady in isReady }
  }

  private func hint(_ edge: VerticalEdge, isReady: Bool, chapter: ReaderChapterInfo) -> some View {
    VStack(spacing: Spacing.space1) {
      Image(systemName: edge == .top ? "arrow.down" : "arrow.up")
        .rotationEffect(.degrees(isReady ? 180 : 0))
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: isReady)
      title(edge, isReady: isReady).fontWeight(.semibold)
      Text(verbatim: ReaderText.chapterName(chapter)).lineLimit(1)
    }
    .shadowFont(.footnote)
    .foregroundStyle(isReady ? palette.text.color : palette.secondaryText.color)
    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    .padding(.horizontal, insets.width)
    .frame(height: Self.height)
  }

  private func title(_ edge: VerticalEdge, isReady: Bool) -> Text {
    switch (edge, isReady) {
    case (.top, false): Text("Pull for the previous chapter", tableName: "Reader")
    case (.top, true): Text("Release for the previous chapter", tableName: "Reader")
    case (.bottom, false): Text("Pull for the next chapter", tableName: "Reader")
    case (.bottom, true): Text("Release for the next chapter", tableName: "Reader")
    }
  }
}
