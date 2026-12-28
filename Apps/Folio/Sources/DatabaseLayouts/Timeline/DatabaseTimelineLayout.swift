import FolioCore
import ShadowDesignSystem
import SwiftUI

struct DatabaseTimelineLayout: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  @State private var state = TimelineState()
  @ScaledMetric(relativeTo: .subheadline) private var textScale: CGFloat = 1
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.layoutDirection) private var direction

  var body: some View {
    let scale = state.scale ?? snapshot.view.options.timelineScale
    let sharesLanes = state.sharesLanes ?? snapshot.view.options.sharesLanes
    let data = state.data(snapshot, scale, model.today, sharesLanes: sharesLanes)
    VStack(spacing: 0) {
      TimelineBar(model: model, state: state, data: data)
      if snapshot.rows.isEmpty, snapshot.groups.isEmpty || LayoutActions(model).hiding(snapshot) != nil {
        LayoutEmptyState(model: model, snapshot: snapshot)
      } else {
        GeometryReader { proxy in
          let geometry = TimelineGeometry(data.range, scale, viewport: proxy.size.width, title: title(in: proxy.size.width, sharesLanes))
          TimelineView(model: model, state: state, snapshot: snapshot, data: data, geometry: geometry, room: proxy.size.height, height: height, head: head)
            .onChange(of: geometry, initial: true) { state.fit(geometry, today: model.today, direction) }
        }
      }
    }
    .modifier(
      LayoutExtent(style: model.style, height: snapshot.rows.isEmpty ? LayoutExtent.most : CGFloat(data.lines.count) * height + head + ShadowMetrics.tapTarget + Spacing.space4)
    )
    .modifier(LayoutUpkeep(model: model, snapshot: snapshot, folds: state.folds))
    .onChange(of: snapshot) { state.settle() }
    .onChange(of: snapshot.view.id) { state.reset() }
    .onChange(of: snapshot.view.options.timelineScale) { state.scale = nil }
    .onChange(of: snapshot.view.options.sharesLanes) { state.sharesLanes = nil }
    .task { await state.week.observe(model.services.workspace) }
  }

  private var height: CGFloat { ShadowDensity.current == .touch ? max(ShadowMetrics.rowTouch, ShadowMetrics.rowTouch * min(textScale, 1.8)) : 32 }
  private var head: CGFloat { 2 * TimelineAxis.line * min(max(textScale, 1), 1.8) }

  /// Rows that share lines carry their titles on their bars.
  private func title(in width: CGFloat, _ sharesLanes: Bool) -> CGFloat {
    if sharesLanes { return 0 }
    return sizeClass == .compact || width < 480 ? min(120, width * 0.35) : min(240, width * 0.3)
  }
}

/// The scale of a timeline and the ways through its days. While a bar is pulled it says which days the row would get.
private struct TimelineBar: View {
  let model: DatabaseModel
  let state: TimelineState
  let data: TimelineData
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.layoutDirection) private var direction

  private var range: ClosedRange<CivilDate> { data.range }
  private var scale: TimelineScale { data.scale }

  var body: some View {
    HStack(spacing: Spacing.space1) {
      if let days = state.pull?.days {
        Text(verbatim: RowDays.text(days)).shadowFont(.headline).monospacedDigit().foregroundStyle(ShadowColor.accentText).lineLimit(1).minimumScaleFactor(0.7)
      } else if state.adjusted != nil {
        Text("Pull the bar or its ends", tableName: "DatabaseLayouts").shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary).lineLimit(2)
      } else if sizeClass != .compact {
        scalePicker
      } else {
        Text(Self.name(of: scale)).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary).lineLimit(1)
      }
      Spacer(minLength: Spacing.space2)
      if state.adjusted == nil {
        options
        arrows
      } else {
        Button {
          state.adjusted = nil
        } label: {
          Text("Done", tableName: "DatabaseLayouts").shadowFont(.headline).foregroundStyle(ShadowColor.accentText).frame(minHeight: IconButton.side).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.timelineAdjustDone)
      }
    }
    .frame(minHeight: IconButton.side)
    .padding(.horizontal, Spacing.space3)
    .padding(.vertical, Spacing.space1)
  }

  private var scalePicker: some View {
    Picker(
      selection: Binding {
        scale
      } set: {
        choose($0)
      }
    ) {
      ForEach(TimelineScale.allCases, id: \.self) { Text(Self.name(of: $0)).tag($0) }
    } label: {
      Text("Timeline scale", tableName: "DatabaseLayouts")
    }
    .pickerStyle(.segmented)
    .labelsHidden()
    .fixedSize()
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.timelineScale)
  }

  private var arrows: some View {
    HStack(spacing: 0) {
      IconButton(title: Text("Previous", tableName: "DatabaseLayouts"), systemImage: "chevron.backward", identifier: DatabaseLayoutsAccessibilityID.timelinePrevious) {
        state.step(-1, in: range, scale, today: model.today, direction)
      }
      Button {
        state.show(Double(model.today.dayNumber) + 0.5, in: range, scale, direction)
      } label: {
        Text("Today", tableName: "DatabaseLayouts").shadowFont(.subheadline).frame(minHeight: IconButton.side).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.timelineToday)
      IconButton(title: Text("Next", tableName: "DatabaseLayouts"), systemImage: "chevron.forward", identifier: DatabaseLayoutsAccessibilityID.timelineNext) {
        state.step(1, in: range, scale, today: model.today, direction)
      }
    }
    .foregroundStyle(ShadowColor.textPrimary)
  }

  private var options: some View {
    Menu {
      Group {
        if sizeClass == .compact {
          ForEach(TimelineScale.allCases, id: \.self) { scale in
            ShadowMenuChoice(isSelected: scale == self.scale, identifier: DatabaseLayoutsAccessibilityID.timelineScale(scale.rawValue)) {
              choose(scale)
            } title: {
              Text(Self.name(of: scale))
            }
          }
          Divider()
        }
        ShadowMenuChoice(isSelected: !data.sharesLanes, identifier: DatabaseLayoutsAccessibilityID.timelineOwnLines) {
          share(false)
        } title: {
          Text("One Row per Line", tableName: "DatabaseLayouts")
        }
        ShadowMenuChoice(isSelected: data.sharesLanes, identifier: DatabaseLayoutsAccessibilityID.timelineSharedLines) {
          share(true)
        } title: {
          Text("Rows Share Lines", tableName: "DatabaseLayouts")
        }
      }
      .shadowMenuContent()
    } label: {
      Label(title: { Text("Timeline Options", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "ellipsis") })
        .labelStyle(.iconOnly)
        .frame(minWidth: IconButton.side, minHeight: IconButton.side)
        .contentShape(Rectangle())
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .foregroundStyle(ShadowColor.textPrimary)
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.timelineOptions)
  }

  private func choose(_ scale: TimelineScale) {
    state.scale = scale
    LayoutActions(model).keepScale(scale)
  }

  private func share(_ shares: Bool) {
    state.sharesLanes = shares
    guard !model.isLocked else { return }
    LayoutActions(model).editOptions { $0.sharesLanes = shares }
  }

  private static func name(of scale: TimelineScale) -> LocalizedStringResource {
    switch scale {
    case .week: LocalizedStringResource("Week", table: "DatabaseLayouts")
    case .month: LocalizedStringResource("Month", table: "DatabaseLayouts")
    case .quarter: LocalizedStringResource("Quarter", table: "DatabaseLayouts")
    case .year: LocalizedStringResource("Year", table: "DatabaseLayouts")
    }
  }
}

private struct TimelineView: View {
  let model: DatabaseModel
  let state: TimelineState
  let snapshot: DatabaseSnapshot
  let data: TimelineData
  let geometry: TimelineGeometry
  /// How high the space for it is.
  let room: CGFloat
  let height: CGFloat
  let head: CGFloat
  @Environment(\.layoutDirection) private var direction

  var body: some View {
    ScrollView([.horizontal, .vertical]) {
      LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
        Section {
          // A lazy stack guesses the height of what it has not loaded from the average of what it has, which the taller header would spoil beside the lines.
          LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(data.lines) { line($0).frame(width: geometry.width, height: height, alignment: .leading) }
          }
        } header: {
          TimelineAxis(data: data, geometry: geometry, state: state, today: model.today, firstWeekday: state.week.start, height: head)
        }
      }
      .frame(width: geometry.width, alignment: .leading)
      .frame(minHeight: room, alignment: .topLeading)
      .background(alignment: .topLeading) { TimelineBackdrop(data: data, geometry: geometry, state: state, today: model.today) }
      .overlay(alignment: .topLeading) {
        if let y = state.insertion?.y { ShadowColor.accent.frame(height: 2).padding(.top, max(y - 1, 0)).allowsHitTesting(false).accessibilityHidden(true) }
      }
    }
    .defaultScrollAnchor(.topLeading)
    .driven(by: state.scroll, direction) { state.scrolled($0) }
    .onScrollPhaseChange { _, phase in if phase == .idle { state.rest(in: data.range, data.scale) } }
    .scrollDismissesKeyboard(.interactively)
    .coordinateSpace(.named(TimelineState.viewport))
    .onDrop(
      of: [.folioRows],
      delegate: LayoutDrop(
        accepts: { LayoutDrag.shared.rows(in: model.database) != nil }, moved: { state.drag(at: $0, model, snapshot, data) }, left: { state.stopDragging() },
        dropped: { _ in state.drop(model, snapshot, data) })
    )
    .modifier(TimelineKeyboard(model: model, state: state, snapshot: snapshot, data: data))
    .overlay(alignment: .bottom) { if data.sharesLanes { TimelineOutside(data: data, state: state) } }
    .onChange(of: height, initial: true) { state.lineHeight = height }
    .onChange(of: head, initial: true) { state.head = head }
    .onChange(of: shownEdit, initial: true) { _, line in if let line { state.reveal(line: line) } }
  }

  /// The line of the title that is being edited.
  private var shownEdit: Int? { model.editing.flatMap { data.line(of: RowPlace(row: $0.row, group: $0.group)) } }

  @ViewBuilder
  private func line(_ line: TimelineLine) -> some View {
    switch line.id {
    case .item(.group(let key)):
      if let group = line.group {
        LayoutGroupHeading(
          group: group, isFolded: state.folds.isFolded(group), model: model, folds: state.folds, snapshot: snapshot, identifier: DatabaseLayoutsAccessibilityID.timelineGroup(key)
        )
        .padding(.horizontal, Spacing.space2)
        .frame(width: geometry.viewport, height: height, alignment: .leading)
        .background(state.insertion.map { $0.insertion.group == key && $0.y == nil } == true ? ShadowColor.accentSoft : .clear)
        .background(ShadowColor.surfaceApp)
        .overlay(alignment: .bottom) { ShadowColor.borderSubtle.frame(height: 1) }
        .pinnedToLeadingEdge(direction)
      }
    case .item(.adder(let key)):
      LayoutAddRowButton(identifier: DatabaseLayoutsAccessibilityID.timelineNewRow(key)) { LayoutActions(model).addRow(on: state.newDay(model.today), in: key, snapshot) }
        .padding(.horizontal, Spacing.space2)
        .frame(width: max(geometry.title, 120), height: height, alignment: .leading)
        .background(ShadowColor.surfaceApp)
        .pinnedToLeadingEdge(direction)
    case .item(.row(let place)):
      if let row = line.row {
        TimelineRowLine(line: line, place: place, row: row, data: data, geometry: geometry, model: model, state: state, snapshot: snapshot, height: height)
      }
    case .lane(let key, _):
      TimelineTrack(bars: line.bars, group: key, data: data, geometry: geometry, model: model, state: state, snapshot: snapshot, showsTitles: true, height: height)
    }
  }
}

/// The months and days over a timeline, which stay at the top.
struct TimelineAxis: View {
  let data: TimelineData
  let geometry: TimelineGeometry
  let state: TimelineState
  let today: CivilDate
  let firstWeekday: Int
  let height: CGFloat
  @Environment(\.layoutDirection) private var direction

  static let line: CGFloat = 24

  private var scale: TimelineScale { data.scale }

  var body: some View {
    ZStack(alignment: .topLeading) {
      ForEach(TimelinePeriod.heads(of: data.range, scale), id: \.lowerBound) { days in
        if let span = geometry.span(days) { heading(days, width: span.width).placed(x: span.x) }
      }
      ForEach(data.ticks) { tick in
        if let label = label(tick) { self.label(label, of: tick).placed(x: geometry.x(Double(tick.day.dayNumber)), y: height / 2) }
      }
      if let days = state.pull?.days ?? state.target.map({ $0...$0 }), let span = geometry.span(days) {
        ShadowColor.accent.frame(width: max(span.width, 3), height: 3).placed(x: span.x, y: height - 3)
      }
      if geometry.title > 0 {
        ShadowColor.surfaceApp.frame(width: geometry.title, height: height).overlay(alignment: .trailing) { ShadowColor.borderDefault.frame(width: 1) }.pinnedToLeadingEdge(
          direction)
      }
    }
    .frame(width: geometry.width, height: height, alignment: .topLeading)
    .clipped()
    .background(ShadowColor.surfaceApp)
    .overlay(alignment: .bottom) { ShadowColor.borderDefault.frame(height: 1) }
    .accessibilityHidden(true)
  }

  private func heading(_ days: ClosedRange<CivilDate>, width: CGFloat) -> some View {
    let title = geometry.title
    return Text(verbatim: LayoutWords.date(days.lowerBound, scale == .year ? .year : .month))
      .shadowFont(.subheadline)
      .foregroundStyle(ShadowColor.textPrimary)
      .lineLimit(1)
      .padding(.horizontal, Spacing.space2)
      .frame(height: height / 2)
      .slides(direction) { hidden, label in TimelineLabel.shift(hidden: hidden > 0 ? hidden + title : 0, label: label, stretch: width) }
      .frame(width: width, alignment: .leading)
      .clipped()
  }

  private func label(_ text: String, of tick: TimelineLayout.Tick) -> some View {
    let isToday = scale == .week && tick.day == today
    return Text(verbatim: text)
      .shadowFont(.caption)
      .monospacedDigit()
      .foregroundStyle(isToday ? ShadowColor.accentText : ShadowColor.textSecondary)
      .lineLimit(1)
      .fixedSize()
      .padding(.horizontal, Spacing.space2)
      .frame(height: height / 2)
  }

  /// Weeks are named by the day they start on. The first of a month has the month over it.
  private func label(_ tick: TimelineLayout.Tick) -> String? {
    let style = Date.FormatStyle(locale: .autoupdatingCurrent, timeZone: .gmt)
    let date = tick.day.date(in: .gmt)
    return switch scale {
    case .week: date.formatted(style.weekday(.abbreviated).day())
    case .month, .quarter: tick.day.isoWeekday == firstWeekday ? tick.day.day.formatted() : nil
    case .year: date.formatted(style.month(.abbreviated))
    }
  }
}

/// Lines between the days, the days off in a darker shade, and where today is.
private struct TimelineBackdrop: View {
  let data: TimelineData
  let geometry: TimelineGeometry
  let state: TimelineState
  let today: CivilDate
  @Environment(\.layoutDirection) private var direction

  var body: some View {
    ZStack(alignment: .topLeading) {
      if data.scale == .week || data.scale == .month {
        ForEach(TimelinePeriod.weekends(in: data.range), id: \.lowerBound) { days in
          if let span = geometry.span(days) { ShadowColor.surfaceWell.frame(width: span.width).placed(x: span.x) }
        }
      }
      ForEach(data.ticks) { tick in
        (tick.isMajor ? ShadowColor.borderDefault : ShadowColor.borderSubtle).frame(width: 1).placed(x: geometry.x(Double(tick.day.dayNumber)))
      }
      if let target = state.target, let span = geometry.span(target...target) { ShadowColor.accentSoft.frame(width: max(span.width, 3)).placed(x: span.x) }
      if data.range.contains(today) { ShadowColor.accent.frame(width: 2).placed(x: geometry.x(Double(today.dayNumber) + 0.5) - 1) }
      if geometry.title > 0 {
        ShadowColor.surfaceApp.frame(width: geometry.title).overlay(alignment: .trailing) { ShadowColor.borderDefault.frame(width: 1) }.pinnedToLeadingEdge(direction)
      }
    }
    .frame(width: geometry.width, alignment: .topLeading)
    .frame(maxHeight: .infinity, alignment: .topLeading)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

/// The keyboard over a timeline: up and down walk through the rows, left and right move the row in time, Return opens it.
private struct TimelineKeyboard: ViewModifier {
  let model: DatabaseModel
  let state: TimelineState
  let snapshot: DatabaseSnapshot
  let data: TimelineData
  @FocusState private var isFocused: Bool
  @Environment(\.layoutDirection) private var direction

  func body(content: Content) -> some View {
    content
      .focusable(interactions: .edit)
      .focused($isFocused)
      .focusEffectDisabled()
      .onKeyPress(phases: [.down, .repeat]) { press in handle(press) }
      .onChange(of: state.cursor) { if state.cursor != nil, model.editing == nil { isFocused = true } }
      .onChange(of: model.editing) { old, new in
        guard let old, new == nil else { return }
        state.cursor = RowPlace(row: old.row, group: old.group)
        isFocused = true
      }
  }

  private func handle(_ press: KeyPress) -> KeyPress.Result {
    guard isFocused, model.editing == nil, press.modifiers.isDisjoint(with: [.control]) else { return .ignored }
    switch press.key {
    case .upArrow, .downArrow:
      guard press.modifiers.isDisjoint(with: [.command, .option]), let next = data.moved(state.cursor, by: press.key == .upArrow ? -1 : 1) else { return .ignored }
      state.cursor = next
      if let line = data.line(of: next) { state.reveal(line: line) }
    case .leftArrow, .rightArrow:
      guard !press.modifiers.contains(.command) else { return .ignored }
      return move((press.key == .rightArrow) != (direction == .rightToLeft), press.modifiers)
    case .pageUp: state.step(-1, in: data.range, data.scale, today: model.today, direction)
    case .pageDown: state.step(1, in: data.range, data.scale, today: model.today, direction)
    case .return:
      guard let cursor = state.cursor else { return .ignored }
      if press.modifiers.contains(.option) { model.editing = CellPlace(row: cursor.row, field: .title, group: cursor.group) } else { model.open(cursor.row) }
    case .space:
      guard let cursor = state.cursor else { return .ignored }
      LayoutActions(model).toggle(cursor.row)
    case .escape:
      if state.adjusted != nil {
        state.adjusted = nil
      } else if !model.selection.isEmpty {
        model.selection = []
      } else if state.cursor != nil {
        state.cursor = nil
      } else {
        return .ignored
      }
    case "t" where press.modifiers.isDisjoint(with: [.command, .option]): state.show(Double(model.today.dayNumber) + 0.5, in: data.range, data.scale, direction)
    case _ where GridKey.isDelete(press.key):
      guard press.modifiers.contains(.command), let cursor = state.cursor else { return .ignored }
      model.trash(LayoutActions(model).affected(by: cursor.row, snapshot))
    default: return .ignored
    }
    return .handled
  }

  /// By a day, with Shift by a week, and with Option only the last day. Without a row the days scroll.
  private func move(_ isLater: Bool, _ modifiers: EventModifiers) -> KeyPress.Result {
    guard let cursor = state.cursor else {
      state.step(isLater ? 1 : -1, in: data.range, data.scale, today: model.today, direction)
      return .handled
    }
    guard LayoutActions.canChangeDates(snapshot) else { return .handled }
    let rows = LayoutActions(model).affected(by: cursor.row, snapshot)
    let nudge: DateNudge =
      if modifiers.contains(.option) { isLater ? .endLater : .endEarlier } else if modifiers.contains(.shift) { isLater ? .weekLater : .weekEarlier } else {
        isLater ? .dayLater : .dayEarlier
      }
    nudge.apply(to: rows, model, snapshot)
    return .handled
  }
}
