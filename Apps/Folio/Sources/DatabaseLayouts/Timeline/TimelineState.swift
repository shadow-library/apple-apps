import FolioCore
import Observation
import SwiftUI

/// A timeline on screen: the days it covers, where it is scrolled to, and what is being pulled or dropped.
@MainActor
@Observable
final class TimelineState {
  /// The space of the viewport, which a pointer moves over while the days scroll under it.
  nonisolated static let viewport = "folio-timeline"

  let scroll = ScrollDriver()
  let folds = GroupFolds()
  let week = LayoutWeek()
  /// A day of the period that is covered with its neighbors; nil stays with today.
  private(set) var day: CivilDate?
  /// Chosen here, which the view takes over unless it is locked.
  var scale: TimelineScale?
  var sharesLanes: Bool?
  /// The row the keyboard is at.
  var cursor: RowPlace?
  /// The row whose bar can be pulled by touch.
  var adjusted: PageID?
  /// The days that show, as day numbers.
  private(set) var visible = 0...0
  private(set) var pull: TimelinePull?
  /// The day a drop would hit.
  private(set) var target: CivilDate?
  private(set) var insertion: (insertion: GridInsertion, y: CGFloat?)?

  @ObservationIgnored private(set) var geometry: TimelineGeometry?
  /// The time in the middle of the viewport, which stays there when the days get another width.
  @ObservationIgnored private var middle: Double?
  @ObservationIgnored var lineHeight: CGFloat = 1
  @ObservationIgnored var head: CGFloat = 0
  @ObservationIgnored private var origin: (drag: Int, day: CivilDate?)?
  @ObservationIgnored private var letting: Task<Void, Never>?
  @ObservationIgnored private var cached: (key: Key, snapshot: DatabaseSnapshot, data: TimelineData)?

  private struct Key: Equatable {
    let scale: TimelineScale
    let day: CivilDate
    let firstWeekday: Int
    let sharesLanes: Bool
    let folded: Set<RowGroup.Key>
  }

  func data(_ snapshot: DatabaseSnapshot, _ scale: TimelineScale, _ today: CivilDate, sharesLanes: Bool) -> TimelineData {
    let key = Key(scale: scale, day: day ?? today, firstWeekday: week.start, sharesLanes: sharesLanes, folded: folds.folded(snapshot.groups))
    if let cached, cached.key == key, cached.snapshot == snapshot { return cached.data }
    let data = TimelineData(snapshot, scale: scale, around: key.day, firstWeekday: key.firstWeekday, sharesLanes: sharesLanes, folded: key.folded)
    cached = (key, snapshot, data)
    return data
  }

  /// Another view starts from its own settings; the days that show stay.
  func reset() {
    scale = nil
    sharesLanes = nil
    adjusted = nil
    cancelPull()
  }

  // Scrolling

  /// The days have another width or cover another time: what was in the middle stays there.
  func fit(_ geometry: TimelineGeometry, today: CivilDate, _ direction: LayoutDirection) {
    let middle = middle ?? Double(today.dayNumber) + 0.5
    self.geometry = geometry
    self.middle = middle
    show(offset: geometry.offset(middle: middle), direction)
  }

  func scrolled(_ place: ScrollPlace) {
    guard let geometry, abs(place.content.width - geometry.width) < 1 else { return }
    middle = geometry.middle(offset: place.offset.x)
    let visible = geometry.visible(offset: place.offset.x)
    if visible != self.visible { self.visible = visible }
  }

  /// Once the days come to rest in a neighboring period, that one is covered with its own neighbors, so that there is no end to scroll against.
  func rest(in range: ClosedRange<CivilDate>, _ scale: TimelineScale) {
    guard let middle, pull == nil, target == nil else { return }
    let shown = CivilDate(dayNumber: Int(middle.rounded(.down)))
    if TimelineLayout.range(of: scale, around: shown, firstWeekday: week.start) != range { day = shown }
  }

  /// Brings a time to the middle, whether or not it is covered now.
  func show(_ time: Double, in range: ClosedRange<CivilDate>, _ scale: TimelineScale, _ direction: LayoutDirection) {
    let shown = CivilDate(dayNumber: Int(time.rounded(.down)))
    middle = time
    let isCovered = TimelineLayout.range(of: scale, around: shown, firstWeekday: week.start) == range
    day = shown
    if isCovered, let geometry { show(offset: geometry.offset(middle: time), direction) }
  }

  /// Brings a row's bar into sight.
  func show(_ row: DatedRow, _ data: TimelineData, _ direction: LayoutDirection) {
    guard let geometry else { return }
    show(geometry.middle(of: row.first...row.last), in: data.range, data.scale, direction)
  }

  func step(_ count: Int, in range: ClosedRange<CivilDate>, _ scale: TimelineScale, today: CivilDate, _ direction: LayoutDirection) {
    let time = middle ?? Double(today.dayNumber) + 0.5
    let day = CivilDate(dayNumber: Int(time.rounded(.down)))
    show(Double(TimelinePeriod.step(scale, count, from: day).dayNumber) + time - time.rounded(.down), in: range, scale, direction)
  }

  /// The day a new row gets: today while it shows, otherwise the one in the middle.
  func newDay(_ today: CivilDate) -> CivilDate { visible.contains(today.dayNumber) ? today : middle.map { CivilDate(dayNumber: Int($0.rounded(.down))) } ?? today }

  private func show(offset: CGFloat, _ direction: LayoutDirection) {
    guard let geometry else { return }
    scroll.scroll(to: offset, width: geometry.width, viewport: geometry.viewport, direction)
    let visible = geometry.visible(offset: offset)
    if visible != self.visible { self.visible = visible }
  }

  func reveal(line: Int) {
    let place = scroll.place
    scroll.reveal(
      CGRect(x: place.offset.x, y: head + CGFloat(line) * lineHeight, width: 1, height: lineHeight), covered: EdgeInsets(top: head, leading: 0, bottom: 0, trailing: 0))
  }

  // Pulling bars

  /// `start` is where the pointer went down and `point` where it is, both in the viewport.
  func pull(_ part: TimelinePull.Part, _ row: DatedRow, with others: [DatedRow], from start: CGPoint, to point: CGPoint) {
    guard let geometry else { return }
    if pull == nil || pull?.isReleased == true {
      letting?.cancel()
      pull = TimelinePull(part, row, with: others, at: geometry.time(at: scroll.content(at: start).x))
    }
    let update = { @MainActor [self] in
      guard var pull, !pull.isReleased else { return }
      let shift = pull.shift
      pull.move(to: geometry.time(at: scroll.content(at: point).x))
      // A bar that left the days altogether would take its own drag with it.
      if pull.shift != shift, pull.days.flatMap(geometry.span) != nil { self.pull = pull }
    }
    update()
    scroll.follow(point, .horizontal, covered: EdgeInsets(top: 0, leading: geometry.title, bottom: 0, trailing: 0), update)
  }

  func finishPull(_ model: DatabaseModel, _ snapshot: DatabaseSnapshot) {
    scroll.stop()
    guard var pull, !pull.isReleased else { return }
    let changes = pull.changes
    guard !changes.isEmpty else { return cancelPull() }
    pull.release()
    self.pull = pull
    let actions = LayoutActions(model)
    if pull.part == .whole { actions.move(changes.map { RowMove(row: $0.row, day: $0.days.lowerBound) }, snapshot) } else { actions.setDays(changes, snapshot) }
    // A change that fails brings no new rows, and the bars go back by themselves.
    letting = Task { [weak self] in
      try? await Task.sleep(for: .seconds(1))
      if !Task.isCancelled { self?.settle() }
    }
  }

  /// The rows have changed, so the bars stand where they say.
  func settle() {
    guard pull?.isReleased == true else { return }
    letting?.cancel()
    pull = nil
  }

  /// A pull that the system took away.
  func cancelPull() {
    guard pull != nil, pull?.isReleased != true else { return }
    scroll.stop()
    pull = nil
  }

  // Dropping rows

  /// Over the titles rows are put in order; over the days they get another date.
  func drag(at point: CGPoint, _ model: DatabaseModel, _ snapshot: DatabaseSnapshot, _ data: TimelineData) -> Bool {
    guard let geometry, let (_, source) = LayoutDrag.shared.rows(in: model.database) else { return false }
    let isOverTitles = scroll.viewport(point).x < geometry.title
    if origin?.drag != LayoutDrag.shared.number { origin = (LayoutDrag.shared.number, isOverTitles ? nil : geometry.date(at: scroll.content(at: point).x)) }
    let actions = LayoutActions(model)
    let update = { @MainActor [self] in
      let content = scroll.content(at: point)
      let day = isOverTitles || !LayoutActions.canChangeDates(snapshot) ? nil : geometry.date(at: content.x)
      if day != target { target = day }
      var found = isOverTitles ? TimelineInsertion.find(at: content.y, head: head, line: lineHeight, in: data.lines, arranges: actions.canArrange) : nil
      if let insertion = found?.insertion {
        let changesGroup = insertion.group != source && !snapshot.groups.isEmpty
        if !(changesGroup ? actions.canChangeGroup(snapshot) : actions.canArrange) { found = nil }
      }
      if found?.insertion != insertion?.insertion || found?.y != insertion?.y { insertion = found }
    }
    update()
    scroll.follow(
      point, isOverTitles ? .vertical : [.horizontal, .vertical], covered: EdgeInsets(top: head, leading: isOverTitles ? 0 : geometry.title, bottom: 0, trailing: 0), update)
    return target != nil || insertion != nil
  }

  func stopDragging() {
    scroll.stop()
    if target != nil { target = nil }
    if insertion != nil { insertion = nil }
  }

  func drop(_ model: DatabaseModel, _ snapshot: DatabaseSnapshot, _ data: TimelineData) -> Bool {
    guard let (rows, source) = LayoutDrag.shared.rows(in: model.database) else { return false }
    let actions = LayoutActions(model)
    if let insertion = insertion?.insertion {
      actions.drop(rows, from: source, to: insertion.group, at: insertion.spot)
    } else if let target {
      let from = origin.flatMap { $0.drag == LayoutDrag.shared.number ? $0.day : nil }
      actions.move(CalendarMove.moves(rows, dates: data.dates, from: from, to: target), snapshot)
    } else {
      return false
    }
    return true
  }
}
