import ReaderCore
import ShadowDesignSystem
import SwiftUI

nonisolated struct ChapterPull: Equatable, Sendable {
  /// How far the page is held past its edge. The page gives way ever more slowly there, so this takes about 200 points of finger travel.
  static let threshold: CGFloat = 96

  let edge: VerticalEdge
  let distance: CGFloat

  var progress: Double { min(1, distance / Self.threshold) }
  var isReady: Bool { distance >= Self.threshold }
}

/// Only a drag that starts at the edge can pull, so reading on past the end of a chapter with one long drag never leaves it.
nonisolated struct ChapterPullTracker: Sendable {
  static let startSlop: CGFloat = 24

  private var edges: Set<VerticalEdge> = []

  /// The distances are how much text is left above and below the view; they are negative while the page is held past that edge.
  mutating func began(above: CGFloat, below: CGFloat, allowed: Set<VerticalEdge>) {
    edges = allowed.filter { ($0 == .top ? above : below) <= Self.startSlop }
  }

  func pull(above: CGFloat, below: CGFloat) -> ChapterPull? {
    if above < 0, edges.contains(.top) { return ChapterPull(edge: .top, distance: -above) }
    if below < 0, edges.contains(.bottom) { return ChapterPull(edge: .bottom, distance: -below) }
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
}

struct ChapterPullHint: View {
  let state: ChapterPullState
  let previous: ReaderChapterInfo?
  let next: ReaderChapterInfo?
  let palette: ReaderPalette
  let insets: CGSize
  let clearance: CGFloat
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    ZStack {
      if let pull = state.pull, let chapter = pull.edge == .top ? previous : next {
        hint(pull, chapter: chapter)
          .padding(.top, pull.edge == .top ? clearance : 0)
          .padding(.bottom, pull.edge == .bottom ? insets.height : 0)
          .frame(maxHeight: .infinity, alignment: pull.edge == .top ? .top : .bottom)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
    .sensoryFeedback(.impact, trigger: state.pull?.isReady == true) { _, isReady in isReady }
  }

  private func hint(_ pull: ChapterPull, chapter: ReaderChapterInfo) -> some View {
    VStack(spacing: Spacing.space1) {
      Image(systemName: pull.edge == .top ? "arrow.down" : "arrow.up")
        .rotationEffect(.degrees(pull.isReady ? 180 : 0))
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: pull.isReady)
      title(pull).fontWeight(.semibold)
      Text(verbatim: ReaderText.chapterName(chapter)).lineLimit(1)
    }
    .shadowFont(.footnote)
    .foregroundStyle(pull.isReady ? palette.text.color : palette.secondaryText.color)
    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    .padding(.horizontal, insets.width)
    .frame(height: ChapterPull.threshold)
    .opacity(max(0, pull.progress * 2 - 1))
  }

  private func title(_ pull: ChapterPull) -> Text {
    switch (pull.edge, pull.isReady) {
    case (.top, false): Text("Pull for the previous chapter", tableName: "Reader")
    case (.top, true): Text("Release for the previous chapter", tableName: "Reader")
    case (.bottom, false): Text("Pull for the next chapter", tableName: "Reader")
    case (.bottom, true): Text("Release for the next chapter", tableName: "Reader")
    }
  }
}
