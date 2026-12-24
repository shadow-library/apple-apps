import FolioCore
import ShadowDesignSystem
import SwiftUI

/// Edits a date with or without a time and an end, for cells, form answers and date mentions alike.
struct DateValueEditor: View {
  @Binding var value: DateValue?
  let today: CivilDate
  var allowsEnd = true
  /// What Clear does where there can be dates to take away that `value` does not show.
  var clear: (() -> Void)?

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      DatePicker(selection: start, displayedComponents: hasTime ? [.date, .hourAndMinute] : [.date]) { Text("Date", tableName: "Shared") }
        .accessibilityIdentifier(SharedAccessibilityID.dateStart)
      if allowsEnd, value?.end != nil {
        DatePicker(selection: end, in: start.wrappedValue..., displayedComponents: hasTime ? [.date, .hourAndMinute] : [.date]) { Text("End date", tableName: "Shared") }
          .accessibilityIdentifier(SharedAccessibilityID.dateEnd)
      }
      if allowsEnd {
        Toggle(isOn: Binding(get: { value?.end != nil }, set: setHasEnd)) { Text("End date", tableName: "Shared") }
          .accessibilityIdentifier(SharedAccessibilityID.dateHasEnd)
      }
      Toggle(isOn: Binding(get: { hasTime }, set: setHasTime)) { Text("Include time", tableName: "Shared") }
        .accessibilityIdentifier(SharedAccessibilityID.dateHasTime)
      HStack(spacing: Spacing.space3) {
        Button {
          value = DateValue(today)
        } label: {
          Text("Today", tableName: "Shared")
        }
        .accessibilityIdentifier(SharedAccessibilityID.dateToday)
        Spacer()
        Button(role: .destructive) {
          if let clear { clear() } else { value = nil }
        } label: {
          Text("Clear", tableName: "Shared")
        }
        .disabled(value == nil && clear == nil)
        .accessibilityIdentifier(SharedAccessibilityID.dateClear)
      }
    }
    .environment(\.timeZone, .gmt)
  }

  private var hasTime: Bool { value?.hasTime == true }
  private var current: DateValue { value ?? DateValue(today) }

  private var start: Binding<Date> {
    Binding {
      current.start.date(minute: current.startMinute ?? 0, in: .gmt)
    } set: { date in
      let (day, minute) = parts(of: date)
      let old = current
      let shifted = old.end.map { $0.adding(days: day.dayNumber - old.start.dayNumber) }
      value = DateValue(day, minute: old.hasTime ? minute : nil, end: shifted, endMinute: old.endMinute)
    }
  }

  private var end: Binding<Date> {
    Binding {
      (current.end ?? current.start).date(minute: current.endMinute ?? current.startMinute ?? 0, in: .gmt)
    } set: { date in
      let (day, minute) = parts(of: date)
      value = DateValue(current.start, minute: current.startMinute, end: day, endMinute: current.hasTime ? minute : nil)
    }
  }

  private func parts(of date: Date) -> (CivilDate, Int) {
    let day = CivilDate(date, in: .gmt)
    return (day, Int(date.timeIntervalSince(day.date(in: .gmt)) / 60))
  }

  private func setHasEnd(_ hasEnd: Bool) {
    let old = current
    value = hasEnd ? DateValue(old.start, minute: old.startMinute, end: old.start.adding(days: 1), endMinute: old.startMinute) : DateValue(old.start, minute: old.startMinute)
  }

  private func setHasTime(_ hasTime: Bool) {
    let old = current
    value = DateValue(old.start, minute: hasTime ? 9 * 60 : nil, end: old.end, endMinute: hasTime && old.end != nil ? 10 * 60 : nil)
  }
}
