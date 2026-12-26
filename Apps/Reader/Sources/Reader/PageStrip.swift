import SwiftUI

struct PageTurn: Equatable {
  let step: Int
  let id = UUID()
}

/// Which slot of a strip is on screen. A scroll view can drop an offset it is given before its first layout, or move by itself when it is laid out again, so a
/// slot counts as shown only once its own offset is read back, and only a move the reader made turns the page.
nonisolated struct PageTrack: Equatable, Sendable {
  enum Phase: Sendable {
    case placing
    case turning
    case moving
    case resting
  }

  enum Outcome: Equatable, Sendable {
    case none
    case place(CGFloat)
    case arrived(Int)
  }

  let count: Int
  let width: CGFloat
  let isReversed: Bool
  private(set) var slot: Int
  private(set) var nearest: Int
  private(set) var phase = Phase.placing

  init(count: Int, width: CGFloat, isReversed: Bool, slot: Int) {
    self.count = max(1, count)
    self.width = width
    self.isReversed = isReversed
    self.slot = min(max(0, slot), self.count - 1)
    nearest = self.slot
  }

  var built: Range<Int> { max(0, nearest - 2)..<min(count, nearest + 3) }

  func x(of slot: Int) -> CGFloat {
    CGFloat(isReversed ? count - 1 - slot : slot) * width
  }

  mutating func turn(to slot: Int) {
    self.slot = min(max(0, slot), count - 1)
    phase = .turning
  }

  mutating func scrolled(_ scroll: ScrollPhase) {
    switch (scroll, phase) {
    case (.idle, _), (.animating, .turning), (.animating, .placing): return
    case (_, .placing): slot = nearest
    default: break
    }
    phase = .moving
  }

  mutating func saw(offset: CGFloat, isIdle: Bool) -> Outcome {
    guard width > 0 else { return .none }
    let place = min(max(0, Int((offset / width).rounded())), count - 1)
    nearest = isReversed ? count - 1 - place : place
    let settled = abs(offset - x(of: nearest)) <= 1 ? nearest : nil
    switch phase {
    case .placing, .resting:
      guard settled != slot else {
        phase = .resting
        return .none
      }
      return .place(x(of: slot))
    case .turning:
      if settled == slot { phase = .resting }
      return .none
    case .moving:
      guard let settled else { return .none }
      if isIdle { phase = .resting }
      guard settled != slot else { return .none }
      slot = settled
      return .arrived(settled)
    }
  }
}

/// A row of pages the width of the screen. Its content has its full width from the first layout, and only the slots near the one shown are built.
struct PageStrip<Slot: View>: View {
  private static var placementRetry: Duration { .milliseconds(50) }
  private static var placementTries: Int { 40 }

  let frame: CGSize
  let pages: Range<Int>
  let turn: PageTurn?
  let arrived: (Int) -> Void
  let slot: (Int) -> Slot
  @State private var track: PageTrack
  @State private var position: ScrollPosition
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// `pages` are the slots a turn moves to on the strip; one before or after them stands for a neighbouring chapter, which `arrived` opens at once.
  init(
    count: Int, pages: Range<Int>, start: Int, frame: CGSize, isReversed: Bool, turn: PageTurn?, arrived: @escaping (Int) -> Void,
    @ViewBuilder slot: @escaping (Int) -> Slot
  ) {
    self.frame = frame
    self.pages = pages
    self.turn = turn
    self.arrived = arrived
    self.slot = slot
    let track = PageTrack(count: count, width: frame.width, isReversed: isReversed, slot: start)
    _track = State(initialValue: track)
    _position = State(initialValue: ScrollPosition(x: track.x(of: track.slot)))
  }

  var body: some View {
    ScrollView(.horizontal) {
      ZStack(alignment: .topLeading) {
        Color.clear.frame(width: frame.width * CGFloat(track.count), height: frame.height)
        ForEach(track.built, id: \.self) { index in
          slot(index).frame(width: frame.width, height: frame.height).offset(x: track.x(of: index))
        }
      }
    }
    .scrollTargetBehavior(.paging)
    .scrollPosition($position)
    .scrollIndicators(.hidden)
    .environment(\.layoutDirection, .leftToRight)
    .onScrollPhaseChange { _, phase, context in
      track.scrolled(phase)
      if phase == .idle { read(context.geometry.contentOffset.x, isIdle: true) }
    }
    .onScrollGeometryChange(for: StripReading.self) {
      StripReading(offset: $0.contentOffset.x, width: $0.contentSize.width)
    } action: { _, reading in
      if reading.width >= frame.width * CGFloat(track.count) - 1 { read(reading.offset, isIdle: false) }
    }
    .onChange(of: turn) { _, turn in if let turn { step(by: turn.step) } }
    .task { await place() }
  }

  private func read(_ offset: CGFloat, isIdle: Bool) {
    switch track.saw(offset: offset, isIdle: isIdle) {
    case .none: return
    case .place(let x): position = ScrollPosition(x: x)
    case .arrived(let slot): arrived(slot)
    }
  }

  private func step(by step: Int) {
    let next = track.slot + step
    guard next >= 0, next < track.count else { return }
    guard pages.contains(next) else { return arrived(next) }
    track.turn(to: next)
    arrived(next)
    withAnimation(reduceMotion ? nil : .smooth) { position.scrollTo(x: track.x(of: next)) }
  }

  private func place() async {
    for _ in 0..<Self.placementTries where track.phase == .placing {
      try? await Task.sleep(for: Self.placementRetry)
      guard !Task.isCancelled, track.phase == .placing else { return }
      position.scrollTo(x: track.x(of: track.slot))
    }
  }
}

private struct StripReading: Equatable {
  let offset: CGFloat
  let width: CGFloat
}
