import FolioCore
import ShadowDesignSystem
import SwiftUI

/// The weeks of a month under each other, or one week with all its rows. Rows lie over the days as bars.
struct CalendarGrid: View {
  let model: DatabaseModel
  let state: CalendarState
  let snapshot: DatabaseSnapshot
  let mode: CalendarMode
  let day: CivilDate
  let data: CalendarData
  @ScaledMetric(relativeTo: .footnote) private var scale: CGFloat = 1
  @Environment(\.layoutDirection) private var direction

  var body: some View {
    VStack(spacing: 0) {
      WeekdayNames(days: data.layout.weeks.first?.days ?? [], isShort: false)
      GeometryReader { proxy in
        let geometry = geometry(in: proxy.size)
        ScrollView {
          VStack(spacing: 0) {
            ForEach(data.layout.weeks) { week in
              CalendarWeekView(week: week, geometry: geometry, model: model, state: state, snapshot: snapshot, mode: mode, data: data)
            }
          }
        }
        .scrollBounceBehavior(.basedOnSize)
        .driven(by: state.scroll, direction)
        .onDrop(
          of: [.folioRows],
          delegate: LayoutDrop(
            accepts: { LayoutActions.canChangeDates(snapshot) && LayoutDrag.shared.rows(in: model.database) != nil }, moved: { state.drag(at: $0, model, data.layout) },
            left: { state.stopDragging() }, dropped: { _ in state.drop(model, snapshot, data.dates) })
        )
        .onChange(of: geometry, initial: true) { state.geometry = geometry }
      }
    }
    .modifier(CalendarKeyboard(model: model, state: state, day: day, period: data.layout.period, mode: mode))
    .onChange(of: hiddenEdit, initial: true) { _, day in if let day { state.opened = day } }
  }

  private func geometry(in size: CGSize) -> CalendarGeometry {
    let head = 28 * min(scale, 1.5)
    let isTouch = ShadowDensity.current == .touch
    let lane = (mode == .week ? 44 : isTouch ? 28 : 23) * min(scale, 1.8)
    let weeks = data.layout.weeks
    let least =
      mode == .week ? CalendarGeometry.height(lanes: weeks.first?.laneCount ?? 0, head: head, lane: lane) + ShadowMetrics.tapTarget : head + 3 * lane + CalendarGeometry.margin
    let height = max((size.height / CGFloat(max(weeks.count, 1))).rounded(.down), least)
    return CalendarGeometry(width: size.width, weekHeight: height, head: head, lane: lane, weekCount: weeks.count)
  }

  /// The first day of the row whose title is edited when the row is one of those that do not fit, so that its day opens and shows it.
  private var hiddenEdit: CivilDate? {
    guard let editing = model.editing, let dated = data.dates[editing.row] else { return nil }
    for week in data.layout.weeks {
      if let bar = week.bars.first(where: { $0.row == editing.row }) { return bar.lane < state.geometry.shownLanes(of: week.laneCount) ? nil : max(dated.first, week.days[0]) }
    }
    return nil
  }
}

struct WeekdayNames: View {
  let days: [CivilDate]
  /// One letter each, where there is no room for more.
  let isShort: Bool

  var body: some View {
    HStack(spacing: 0) {
      ForEach(days, id: \.self) { day in
        Text(verbatim: name(day)).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary).lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity)
      }
    }
    .padding(.vertical, Spacing.space1)
    .accessibilityHidden(true)
  }

  private func name(_ day: CivilDate) -> String {
    day.date(in: .gmt).formatted(Date.FormatStyle(locale: .autoupdatingCurrent, timeZone: .gmt).weekday(isShort ? .narrow : .abbreviated))
  }
}

private struct CalendarWeekView: View {
  let week: CalendarLayout.Week
  let geometry: CalendarGeometry
  let model: DatabaseModel
  let state: CalendarState
  let snapshot: DatabaseSnapshot
  let mode: CalendarMode
  let data: CalendarData

  var body: some View {
    let lanes = geometry.shownLanes(of: week.laneCount)
    let hidden = week.hiddenCounts(showing: lanes)
    ZStack(alignment: .topLeading) {
      HStack(spacing: 0) {
        ForEach(week.days, id: \.self) { day in
          CalendarDayCell(
            day: day, isInPeriod: mode == .week || data.layout.period.contains(day), head: geometry.head, model: model, state: state, snapshot: snapshot, data: data)
        }
      }
      ForEach(week.bars.filter { $0.lane < lanes }) { bar in
        if let row = data.rows[bar.row] {
          let frame = geometry.frame(columns: bar.columns, lane: bar.lane)
          CalendarBarView(bar: bar, row: row, dated: data.dates[bar.row], color: data.colors[bar.row], isTall: mode == .week, model: model, snapshot: snapshot)
            .frame(width: max(frame.width - 1, 0), height: frame.height)
            .placed(x: frame.minX, y: frame.minY)
        }
      }
      ForEach(Array(hidden.enumerated()), id: \.offset) { column, count in
        if count > 0 {
          let frame = geometry.frame(columns: column...column, lane: lanes)
          more(count, on: week.days[column]).frame(width: frame.width, height: frame.height).placed(x: frame.minX, y: frame.minY)
        }
      }
    }
    .frame(height: geometry.weekHeight, alignment: .top)
    .clipped()
    .overlay(alignment: .bottom) { ShadowColor.borderSubtle.frame(height: 1) }
    .accessibilityElement(children: .contain)
  }

  private func more(_ count: Int, on day: CivilDate) -> some View {
    Button {
      state.opened = day
    } label: {
      Text("+\(count) more", tableName: "DatabaseLayouts")
        .shadowFont(.caption)
        .foregroundStyle(ShadowColor.textSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, Spacing.space2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text("\(count) more on \(LayoutWords.fullDay(day))", tableName: "DatabaseLayouts"))
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.calendarMore(day))
  }
}

/// A day behind the bars: its number, a way to add a row, and the list of its rows when it is opened.
private struct CalendarDayCell: View {
  let day: CivilDate
  let isInPeriod: Bool
  let head: CGFloat
  let model: DatabaseModel
  let state: CalendarState
  let snapshot: DatabaseSnapshot
  let data: CalendarData
  @State private var isHovering = false

  private var isToday: Bool { day == model.today }
  private var isChosen: Bool { state.chosen == day }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 0) {
        number
        Spacer(minLength: 0)
        if isHovering || isChosen { addButton }
      }
      .frame(height: head)
      .padding(.horizontal, Spacing.space1)
      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(background)
    .overlay(alignment: .trailing) { ShadowColor.borderSubtle.frame(width: 1) }
    .overlay { if isChosen { Rectangle().strokeBorder(ShadowColor.accent, lineWidth: 1.5) } }
    .contentShape(Rectangle())
    .onTapGesture { state.chosen = day }
    .simultaneousGesture(TapGesture(count: 2).onEnded { LayoutActions(model).addRow(on: day, snapshot) })
    .onHover { isHovering = $0 }
    .contextMenu {
      Group {
        Button {
          LayoutActions(model).addRow(on: day, snapshot)
        } label: {
          Label(title: { Text("New Row", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "plus") })
        }
        .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.calendarMenuNewRow)
        Button {
          state.opened = day
        } label: {
          Label(title: { Text("Show Rows", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "list.bullet") })
        }
        .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.calendarMenuShowRows)
      }
      .shadowMenuContent()
    }
    .popover(isPresented: isOpened) { CalendarDayList(day: day, model: model, state: state, snapshot: snapshot, data: data).frame(width: 300).frame(maxHeight: 420).shadowTheme() }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(isToday ? Text("\(LayoutWords.fullDay(day)), today", tableName: "DatabaseLayouts") : Text(verbatim: LayoutWords.fullDay(day)))
    .accessibilityValue(Text("\(data.rows(on: day).count) rows", tableName: "DatabaseLayouts"))
    .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction { state.opened = day }
    .accessibilityAction(named: Text("New Row", tableName: "DatabaseLayouts")) { LayoutActions(model).addRow(on: day, snapshot) }
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.calendarDay(day))
  }

  private var isOpened: Binding<Bool> {
    Binding {
      state.opened == day
    } set: {
      if !$0, state.opened == day { state.opened = nil }
    }
  }

  private var background: Color {
    if state.target == day { return ShadowColor.accentSoft }
    return isInPeriod ? .clear : ShadowColor.surfaceWell
  }

  private var number: some View {
    Text(verbatim: day.day == 1 ? day.date(in: .gmt).formatted(Date.FormatStyle(locale: .autoupdatingCurrent, timeZone: .gmt).day().month(.abbreviated)) : day.day.formatted())
      .shadowFont(.footnote)
      .monospacedDigit()
      .lineLimit(1)
      .minimumScaleFactor(0.7)
      .foregroundStyle(isToday ? ShadowColor.onAccent : isInPeriod ? ShadowColor.textPrimary : ShadowColor.textTertiary)
      .padding(.horizontal, Spacing.space1)
      .frame(minWidth: Spacing.space5, minHeight: Spacing.space5)
      .background(isToday ? ShadowColor.accent : .clear, in: Capsule())
  }

  private var addButton: some View {
    Button {
      LayoutActions(model).addRow(on: day, snapshot)
    } label: {
      Label(title: { Text("New Row", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "plus") }).labelStyle(.iconOnly).frame(width: head, height: head).contentShape(
        Rectangle())
    }
    .buttonStyle(.plain)
    .foregroundStyle(ShadowColor.textSecondary)
    .help(Text("New Row", tableName: "DatabaseLayouts"))
  }
}

/// A row over the days it lasts, in the color of its group.
struct CalendarBarView: View {
  let bar: CalendarLayout.Bar
  let row: DatabaseRow
  let dated: DatedRow?
  let color: FolioColor?
  /// Whether there is room for a second line.
  let isTall: Bool
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  @State private var isHovering = false

  private var isEditing: Bool { model.editing?.row == row.id && model.editing?.field == .title }
  private var isSelected: Bool { model.selection.contains(row.id) }

  var body: some View {
    let text = ValueText(shown: snapshot.lookup)
    Group {
      if isEditing {
        LayoutTitleEditor(row: row, model: model, snapshot: snapshot)
          .padding(.horizontal, Spacing.space1)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(ShadowColor.surfaceCard, in: shape)
          .overlay { shape.strokeBorder(ShadowColor.accent, lineWidth: 2) }
      } else {
        content(text)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
          .background(color.map { FolioPalette.tint($0) } ?? ShadowColor.accentSoft, in: shape)
          .overlay { if isSelected || isHovering { shape.strokeBorder(isSelected ? ShadowColor.accent : ShadowColor.borderStrong, lineWidth: isSelected ? 2 : 1) } }
          .contentShape(shape)
          .onTapGesture { LayoutActions(model).tap(row.id, extending: PointerModifiers.isExtending) }
          .onHover { isHovering = $0 }
          .modifier(LayoutRowDrag(row: row, group: nil, model: model))
          .contextMenu { LayoutRowMenu(row: row.id, group: nil, model: model).shadowMenuContent() }
          .help(Text(verbatim: LayoutWords.title(of: row)))
      }
    }
    .padding(.leading, bar.startsEarlier ? 0 : 2)
    .padding(.trailing, bar.endsLater ? 0 : 2)
    .padding(.vertical, 1)
    .accessibilityElement(children: isEditing ? .contain : .ignore)
    .accessibilityLabel(Text(verbatim: LayoutWords.title(of: row)))
    .accessibilityValue(
      Text(verbatim: [dated.map(RowDays.text), RowSpeech.text(row, snapshot.cardFields(of: row), text)].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: ", "))
    )
    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction { model.open(row.id) }
    .modifier(RowDateActions(row: row.id, dated: dated, model: model, snapshot: snapshot))
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.calendarBar(row.id))
  }

  /// Open at the side where the row goes on in another week.
  private var shape: UnevenRoundedRectangle {
    let (start, end) = (bar.startsEarlier ? 0 : Radius.sm, bar.endsLater ? 0 : Radius.sm)
    return UnevenRoundedRectangle(topLeadingRadius: start, bottomLeadingRadius: start, bottomTrailingRadius: end, topTrailingRadius: end, style: .continuous)
  }

  private func content(_ text: ValueText) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: Spacing.space1) {
        if !isTall, let time { Text(verbatim: time).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary).lineLimit(1) }
        LayoutRowTitle(row: row, style: .footnote)
      }
      if isTall {
        let line = ([time] + snapshot.cardFields(of: row).filter { $0.key != snapshot.dateField }.map { text.string(for: row[$0.key], in: $0) }).compactMap(\.self).filter {
          !$0.isEmpty
        }
        if !line.isEmpty { Text(verbatim: line.joined(separator: " · ")).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary).lineLimit(1) }
      }
    }
    .padding(.horizontal, Spacing.space1)
  }

  private var time: String? { bar.startsEarlier ? nil : bar.startMinute.map { DateText.time($0) } }
}

nonisolated enum RowDays {
  /// The days a row lasts, for VoiceOver and for the length of a bar that is being pulled.
  static func text(_ row: DatedRow) -> String {
    let text = text(row.first...row.last)
    return row.startMinute.map { "\(text), \(DateText.time($0))" } ?? text
  }

  static func text(_ days: ClosedRange<CivilDate>) -> String {
    days.lowerBound == days.upperBound ? DateText.day(days.lowerBound) : "\(DateText.day(days.lowerBound)) – \(DateText.day(days.upperBound))"
  }
}

/// The steps in time as actions for VoiceOver.
struct RowDateActions: ViewModifier {
  let row: PageID
  let dated: DatedRow?
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot

  func body(content: Content) -> some View {
    content.accessibilityActions {
      if let dated, LayoutActions.canChangeDates(snapshot) {
        ForEach([DateNudge.dayEarlier, .dayLater, .weekEarlier, .weekLater], id: \.self) { nudge in
          Button {
            nudge.apply(to: [dated.id], model, snapshot)
          } label: {
            Text(nudge.title)
          }
        }
      }
      Button {
        LayoutActions(model).toggle(row)
      } label: {
        Text("Select", tableName: "DatabaseLayouts")
      }
    }
  }
}

/// The keyboard over a calendar: arrows choose a day and turn the page at its edges, Return lists the day's rows, and T goes to today.
private struct CalendarKeyboard: ViewModifier {
  let model: DatabaseModel
  let state: CalendarState
  let day: CivilDate
  let period: ClosedRange<CivilDate>
  let mode: CalendarMode
  @FocusState private var isFocused: Bool
  @Environment(\.layoutDirection) private var direction

  func body(content: Content) -> some View {
    content
      .focusable(interactions: .edit)
      .focused($isFocused)
      .focusEffectDisabled()
      .onKeyPress(phases: [.down, .repeat]) { press in handle(press) }
      .onChange(of: state.chosen) { if state.chosen != nil, model.editing == nil { isFocused = true } }
  }

  private func handle(_ press: KeyPress) -> KeyPress.Result {
    guard isFocused, model.editing == nil, press.modifiers.isDisjoint(with: [.command, .option, .control]) else { return .ignored }
    let forward = direction == .rightToLeft ? -1 : 1
    switch press.key {
    case .leftArrow: move(-forward)
    case .rightArrow: move(forward)
    case .upArrow: move(-7)
    case .downArrow: move(7)
    case .pageUp: show(mode.day(-1, from: day))
    case .pageDown: show(mode.day(1, from: day))
    case .return, .space:
      guard let chosen = state.chosen else { return .ignored }
      state.opened = chosen
    case .escape:
      guard state.chosen != nil else { return .ignored }
      state.chosen = nil
    case "t": show(model.today)
    default: return .ignored
    }
    return .handled
  }

  private func move(_ days: Int) {
    let start = period.contains(model.today) ? model.today : period.lowerBound
    show(state.chosen?.adding(days: days) ?? start)
  }

  private func show(_ day: CivilDate) {
    state.chosen = day
    if !period.contains(day) { state.day = day }
  }
}
