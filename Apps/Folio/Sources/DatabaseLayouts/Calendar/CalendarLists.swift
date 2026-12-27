import FolioCore
import ShadowDesignSystem
import SwiftUI

/// A row in the list of a day, or among those without one.
struct CalendarListRow: View {
  let row: DatabaseRow
  let dated: DatedRow?
  let color: FolioColor?
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  @State private var isHovering = false

  private var isEditing: Bool { model.editing?.row == row.id && model.editing?.field == .title }
  private var isSelected: Bool { model.selection.contains(row.id) }

  var body: some View {
    let fields = snapshot.cardFields(of: row).filter { $0.key != snapshot.dateField }
    let time = dated.flatMap { $0.dayCount > 1 ? RowDays.text($0) : $0.startMinute.map { DateText.time($0) } }
    HStack(spacing: Spacing.space2) {
      Capsule().fill(color.map { FolioPalette.hue($0) } ?? ShadowColor.accent).frame(width: 3).padding(.vertical, Spacing.space1)
      if isEditing {
        LayoutTitleEditor(row: row, model: model, snapshot: snapshot)
      } else {
        VStack(alignment: .leading, spacing: Spacing.space05) {
          LayoutRowTitle(row: row, lines: 2)
          if let time { Text(verbatim: time).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary) }
          if !fields.isEmpty { CardFields(row: row, fields: fields, lookup: snapshot.lookup) }
        }
        Spacer(minLength: 0)
        if isSelected { SelectionMark(isSelected: true) }
      }
    }
    .padding(.horizontal, Spacing.space2)
    .padding(.vertical, Spacing.space1)
    .frame(maxWidth: .infinity, minHeight: ShadowDensity.current == .touch ? ShadowMetrics.tapTarget : ShadowMetrics.rowMac, alignment: .leading)
    .background(isHovering ? ShadowColor.bgHover : .clear, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
    .contentShape(Rectangle())
    .onHover { isHovering = $0 }
    .onTapGesture { if !isEditing { LayoutActions(model).tap(row.id, extending: PointerModifiers.isExtending) } }
    .modifier(LayoutRowDrag(row: row, group: nil, model: model))
    .contextMenu { LayoutRowMenu(row: row.id, group: nil, model: model).shadowMenuContent() }
    .accessibilityElement(children: isEditing ? .contain : .ignore)
    .accessibilityLabel(Text(verbatim: LayoutWords.title(of: row)))
    .accessibilityValue(Text(verbatim: [time, RowSpeech.text(row, fields, ValueText(shown: snapshot.lookup))].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: ", ")))
    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction { model.open(row.id) }
    .modifier(RowDateActions(row: row.id, dated: dated, model: model, snapshot: snapshot))
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.calendarListRow(row.id))
  }
}

/// All rows of one day, with a way to add another.
struct CalendarDayList: View {
  let day: CivilDate
  let model: DatabaseModel
  let state: CalendarState
  let snapshot: DatabaseSnapshot
  let data: CalendarData

  var body: some View {
    let rows = data.rows(on: day)
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space05) {
        Text(verbatim: LayoutWords.fullDay(day))
          .shadowFont(.headline)
          .foregroundStyle(ShadowColor.textPrimary)
          .padding(.horizontal, Spacing.space2)
          .padding(.vertical, Spacing.space1)
          .accessibilityAddTraits(.isHeader)
        if rows.isEmpty {
          Text("No rows on this day", tableName: "DatabaseLayouts").shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary).padding(.horizontal, Spacing.space2)
        }
        ForEach(rows) { row in CalendarListRow(row: row, dated: data.dates[row.id], color: data.colors[row.id], model: model, snapshot: snapshot) }
        LayoutAddRowButton(identifier: DatabaseLayoutsAccessibilityID.calendarNewRow) { LayoutActions(model).addRow(on: day, snapshot) }.padding(.horizontal, Spacing.space2)
      }
      .padding(Spacing.space2)
    }
    .scrollBounceBehavior(.basedOnSize)
  }
}

/// Rows that wait for a date. They are dragged onto a day, or put on the chosen one with a button; a row dropped here loses its date.
struct UndatedDrawer: View {
  let model: DatabaseModel
  let state: CalendarState
  let snapshot: DatabaseSnapshot
  let data: CalendarData

  private var canChange: Bool { LayoutActions.canChangeDates(snapshot) }

  var body: some View {
    let rows = data.layout.undated.compactMap { data.rows[$0] }
    ScrollViewReader { proxy in list(rows).onChange(of: model.editing?.row, initial: true) { _, row in if let row { proxy.scrollTo(row) } } }
      .background(state.dropsDate ? ShadowColor.accentSoft : .clear)
      .onDrop(
        of: [.folioRows],
        delegate: LayoutDrop(
          accepts: { canChange && LayoutDrag.shared.rows(in: model.database) != nil },
          moved: { _ in
            if !state.dropsDate { state.dropsDate = true }
            return true
          }, left: { state.dropsDate = false }, dropped: { _ in drop() }))
  }

  private func list(_ rows: [DatabaseRow]) -> some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: Spacing.space05) {
        Group {
          if rows.isEmpty {
            Text("Every row has a date.", tableName: "DatabaseLayouts")
          } else if canChange {
            Text("Drag a row onto a day, or give it the day you chose.", tableName: "DatabaseLayouts")
          }
        }
        .shadowFont(.footnote)
        .foregroundStyle(ShadowColor.textSecondary)
        .padding(Spacing.space2)
        ForEach(rows) { row in
          HStack(spacing: 0) {
            CalendarListRow(row: row, dated: nil, color: data.colors[row.id], model: model, snapshot: snapshot)
            if canChange { placeButton(row) }
          }
        }
      }
      .padding(Spacing.space2)
    }
  }

  private func placeButton(_ row: DatabaseRow) -> some View {
    let day = state.chosen ?? model.today
    return IconButton(
      title: Text("Move to \(DateText.day(day, today: model.today))", tableName: "DatabaseLayouts"), systemImage: "calendar.badge.plus",
      identifier: DatabaseLayoutsAccessibilityID.calendarPlace(row.id)
    ) {
      LayoutActions(model).move([RowMove(row: row.id, day: day)], snapshot)
    }
    .foregroundStyle(ShadowColor.textSecondary)
  }

  private func drop() -> Bool {
    guard let (rows, _) = LayoutDrag.shared.rows(in: model.database) else { return false }
    let dated = rows.filter { data.dates[$0] != nil }
    if !dated.isEmpty { LayoutActions(model).removeDates(of: dated, snapshot) }
    return !dated.isEmpty
  }
}

/// A month or a week on a phone: days with a dot for each row, and under them the rows of the chosen day.
struct CompactCalendar: View {
  let model: DatabaseModel
  let state: CalendarState
  let snapshot: DatabaseSnapshot
  let mode: CalendarMode
  let day: CivilDate
  let data: CalendarData
  @Environment(\.layoutDirection) private var direction

  var body: some View {
    let chosen = chosen
    VStack(spacing: 0) {
      VStack(spacing: 0) {
        WeekdayNames(days: data.layout.weeks.first?.days ?? [], isShort: true)
        ForEach(data.layout.weeks) { week in
          HStack(spacing: 0) { ForEach(week.days, id: \.self) { cell($0, isChosen: $0 == chosen) } }
        }
      }
      .contentShape(Rectangle())
      .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { value in turn(value.translation) })
      .padding(.horizontal, Spacing.space2)
      ShadowColor.borderSubtle.frame(height: 1).padding(.top, Spacing.space1)
      CalendarDayList(day: chosen, model: model, state: state, snapshot: snapshot, data: data)
    }
  }

  /// Today while it is in sight, otherwise the first day that is.
  private var chosen: CivilDate {
    if let chosen = state.chosen, data.layout.weeks.contains(where: { $0.days.contains(chosen) }) { return chosen }
    return data.layout.period.contains(model.today) ? model.today : data.layout.period.lowerBound
  }

  private func cell(_ day: CivilDate, isChosen: Bool) -> some View {
    let rows = data.rows(on: day)
    let isToday = day == model.today
    return Button {
      state.chosen = day
      if !data.layout.period.contains(day) { state.day = day }
    } label: {
      VStack(spacing: Spacing.space05) {
        Text(day.day, format: .number)
          .shadowFont(.callout)
          .monospacedDigit()
          .lineLimit(1)
          .minimumScaleFactor(0.6)
          .foregroundStyle(
            isChosen
              ? ShadowColor.onAccent : isToday ? ShadowColor.accentText : mode == .week || data.layout.period.contains(day) ? ShadowColor.textPrimary : ShadowColor.textTertiary
          )
          .frame(width: 32, height: 32)
          .background(isChosen ? ShadowColor.accent : .clear, in: Circle())
        HStack(spacing: 2) {
          ForEach(rows.prefix(3)) { row in Circle().fill(data.colors[row.id].map { FolioPalette.hue($0) } ?? ShadowColor.accent).frame(width: 5, height: 5) }
        }
        .frame(height: 5)
      }
      .frame(maxWidth: .infinity, minHeight: ShadowMetrics.tapTarget)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(isToday ? Text("\(LayoutWords.fullDay(day)), today", tableName: "DatabaseLayouts") : Text(verbatim: LayoutWords.fullDay(day)))
    .accessibilityValue(Text("\(rows.count) rows", tableName: "DatabaseLayouts"))
    .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction { state.chosen = day }
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.calendarDay(day))
  }

  /// A swipe across the days turns the page, the way the owner reads.
  private func turn(_ translation: CGSize) {
    guard abs(translation.width) > 60, abs(translation.width) > 2 * abs(translation.height) else { return }
    let step = (translation.width < 0) != (direction == .rightToLeft) ? 1 : -1
    state.day = mode.day(step, from: day)
    state.chosen = nil
  }
}
