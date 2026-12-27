import FolioCore
import ShadowDesignSystem
import SwiftUI

struct DatabaseCalendarLayout: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  @State private var state = CalendarState()
  @Environment(\.horizontalSizeClass) private var sizeClass

  var body: some View {
    let mode = state.mode ?? (snapshot.view.options.timelineScale == .week ? .week : .month)
    let day = state.day ?? model.today
    let data = state.data(snapshot, mode, mode == .month ? day.startOfMonth : day.startOfWeek(firstWeekday: state.week.start))
    let hiding = LayoutActions(model).hiding(snapshot)
    GeometryReader { proxy in
      let isCompact = sizeClass == .compact || proxy.size.width < 480
      VStack(spacing: 0) {
        CalendarBar(model: model, state: state, mode: mode, day: day, data: data, isCompact: isCompact)
        if hiding != nil {
          LayoutEmptyState(model: model, snapshot: snapshot)
        } else if isCompact {
          CompactCalendar(model: model, state: state, snapshot: snapshot, mode: mode, day: day, data: data)
        } else {
          HStack(spacing: 0) {
            CalendarGrid(model: model, state: state, snapshot: snapshot, mode: mode, day: day, data: data)
            if state.showsUndated {
              ShadowColor.borderSubtle.frame(width: 1)
              UndatedDrawer(model: model, state: state, snapshot: snapshot, data: data).frame(width: min(280, proxy.size.width * 0.4)).background(ShadowColor.surfaceApp)
            }
          }
        }
      }
      .onChange(of: isCompact) { state.showsUndated = false }
      .sheet(
        isPresented: Binding {
          state.showsUndated && isCompact
        } set: {
          if isCompact { state.showsUndated = $0 }
        }
      ) {
        UndatedDrawer(model: model, state: state, snapshot: snapshot, data: data)
          .shadowSheetHeader(
            Text("No Date", tableName: "DatabaseLayouts"), contentInsets: .none,
            cancel: ShadowSheetCancel(Text("Done", tableName: "DatabaseLayouts"), identifier: DatabaseLayoutsAccessibilityID.calendarUndatedDone) { state.showsUndated = false }
          )
          .shadowSheetStyle(.partial)
      }
    }
    .modifier(LayoutExtent(style: model.style, height: LayoutExtent.most))
    .modifier(LayoutUpkeep(model: model, snapshot: snapshot))
    .onChange(of: undatedEdit(data), initial: true) { _, row in if row != nil { state.showsUndated = true } }
    .onChange(of: snapshot.view.id) { state.reset() }
    .onChange(of: snapshot.view.options.timelineScale) { state.mode = nil }
    .task { await state.week.observe(model.services.workspace) }
  }

  /// A row that is edited without a date, as one just added from the toolbar. It is only in the drawer.
  private func undatedEdit(_ data: CalendarData) -> PageID? { model.editing.flatMap { data.layout.undated.contains($0.row) ? $0.row : nil } }
}

/// What the calendar shows and the ways to other days.
private struct CalendarBar: View {
  let model: DatabaseModel
  let state: CalendarState
  let mode: CalendarMode
  let day: CivilDate
  let data: CalendarData
  let isCompact: Bool

  var body: some View {
    HStack(spacing: Spacing.space1) {
      Text(verbatim: title).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
      Spacer(minLength: Spacing.space2)
      if isCompact {
        arrows
        options
      } else {
        undated
        Picker(
          selection: Binding {
            mode
          } set: {
            choose($0)
          }
        ) {
          Text("Month", tableName: "DatabaseLayouts").tag(CalendarMode.month)
          Text("Week", tableName: "DatabaseLayouts").tag(CalendarMode.week)
        } label: {
          Text("Calendar range", tableName: "DatabaseLayouts")
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.calendarMode)
        .padding(.horizontal, Spacing.space2)
        arrows
      }
    }
    .padding(.horizontal, Spacing.space3)
    .padding(.vertical, Spacing.space1)
  }

  private var title: String {
    switch mode {
    case .month: LayoutWords.date(day, .month)
    case .week: "\(DateText.day(data.layout.period.lowerBound)) – \(DateText.day(data.layout.period.upperBound))"
    }
  }

  private var arrows: some View {
    HStack(spacing: 0) {
      IconButton(title: Text("Previous", tableName: "DatabaseLayouts"), systemImage: "chevron.backward", identifier: DatabaseLayoutsAccessibilityID.calendarPrevious) { go(-1) }
        // A row that is held over an arrow gets to days that are not on screen.
        .springLoadingBehavior(.enabled)
      Button {
        state.day = nil
        state.chosen = model.today
      } label: {
        Text("Today", tableName: "DatabaseLayouts").shadowFont(.subheadline).frame(minHeight: IconButton.side).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.calendarToday)
      IconButton(title: Text("Next", tableName: "DatabaseLayouts"), systemImage: "chevron.forward", identifier: DatabaseLayoutsAccessibilityID.calendarNext) { go(1) }
        .springLoadingBehavior(.enabled)
    }
    .foregroundStyle(ShadowColor.textPrimary)
  }

  private var undated: some View {
    Button {
      state.showsUndated.toggle()
    } label: {
      HStack(spacing: Spacing.space1) {
        Text("No Date", tableName: "DatabaseLayouts")
        Text(data.layout.undated.count, format: .number).monospacedDigit().foregroundStyle(ShadowColor.textSecondary)
      }
      .shadowFont(.subheadline)
      .padding(.horizontal, Spacing.space2)
      .frame(minHeight: IconButton.side)
      .background(state.showsUndated ? ShadowColor.accentSoft : .clear, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(state.showsUndated ? .isSelected : [])
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.calendarUndated)
  }

  private var options: some View {
    Menu {
      Group {
        ShadowMenuChoice(isSelected: mode == .month, identifier: DatabaseLayoutsAccessibilityID.calendarMonth) {
          choose(.month)
        } title: {
          Text("Month", tableName: "DatabaseLayouts")
        }
        ShadowMenuChoice(isSelected: mode == .week, identifier: DatabaseLayoutsAccessibilityID.calendarWeek) {
          choose(.week)
        } title: {
          Text("Week", tableName: "DatabaseLayouts")
        }
        Divider()
        Button {
          state.showsUndated = true
        } label: {
          Label(title: { Text("No Date", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "tray") })
        }
        .badge(data.layout.undated.count)
        .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.calendarUndated)
      }
      .shadowMenuContent()
    } label: {
      Label(title: { Text("Calendar Options", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "ellipsis") })
        .labelStyle(.iconOnly)
        .frame(minWidth: IconButton.side, minHeight: IconButton.side)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.calendarOptions)
  }

  private func go(_ step: Int) {
    let next = mode.day(step, from: day)
    state.day = next
    state.chosen = nil
    state.opened = nil
  }

  private func choose(_ mode: CalendarMode) {
    // The day that was chosen stays in sight.
    if let chosen = state.chosen { state.day = chosen }
    state.mode = mode
    LayoutActions(model).keepScale(mode == .week ? .week : .month)
  }
}
