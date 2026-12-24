import FolioCore
import Foundation
import ShadowDesignSystem
import SwiftUI

/// When a template makes a page by itself, and where that page goes.
struct TemplateRepeatSection: View {
  let model: TemplateModel
  let shown: TemplateModel.Shown
  @State private var isChoosingPlace = false

  private var template: TemplateRecord { shown.template }

  var body: some View {
    let rule = model.recurrence(template)
    Section {
      Picker(selection: Binding(get: { rule?.frequency }, set: { setFrequency($0, rule) })) {
        Text("Off", tableName: "Templates").tag(RecurrenceFrequency?.none)
        ForEach(RecurrenceFrequency.allCases, id: \.self) { frequency in Text(verbatim: frequency.title).tag(RecurrenceFrequency?.some(frequency)) }
      } label: {
        Text("Make a page", tableName: "Templates")
      }
      .accessibilityIdentifier(TemplatesAccessibilityID.repeatFrequency)
      if let rule {
        days(rule)
        span(rule)
        place
        Toggle(isOn: Binding(get: { rule.isPaused }, set: { change(rule, \.isPaused, $0) })) { Text("Pause for now", tableName: "Templates") }
          .accessibilityIdentifier(TemplatesAccessibilityID.repeatPaused)
        if let problem = shown.detail.recurrenceProblem {
          ShadowValidationMessage(Text(verbatim: TemplateErrors.words(problem)), identifier: TemplatesAccessibilityID.repeatProblem)
        }
        outlook(rule)
      }
    } header: {
      Text("Repeat", tableName: "Templates").setupHeader()
    } footer: {
      if rule == nil {
        Text("The page is made when you open Shadow Folio on its day, or the next time after.", tableName: "Templates")
      }
    }
  }

  @ViewBuilder
  private func days(_ rule: RecurrenceRule) -> some View {
    Stepper(value: Binding(get: { rule.interval }, set: { change(rule, \.interval, $0) }), in: RecurrenceRule.intervals) {
      Text(verbatim: TemplateWords.every(rule))
    }
    .accessibilityIdentifier(TemplatesAccessibilityID.repeatInterval)
    if rule.frequency == .weekly {
      WeekdayPicker(days: Set(rule.weekdays.isEmpty ? [rule.start.isoWeekday] : rule.weekdays)) { change(rule, \.weekdays, $0.sorted()) }
    }
  }

  @ViewBuilder
  private func span(_ rule: RecurrenceRule) -> some View {
    DatePicker(selection: Binding(get: { rule.start.date(in: .gmt) }, set: { setStart(CivilDate($0, in: .gmt), rule) }), displayedComponents: .date) {
      Text("Starts", tableName: "Templates")
    }
    .environment(\.timeZone, .gmt)
    .accessibilityIdentifier(TemplatesAccessibilityID.repeatStart)
    Toggle(isOn: Binding(get: { rule.end != nil }, set: { change(rule, \.end, $0 ? max(rule.start, model.today).adding(months: 3) : nil) })) {
      Text("Ends on a day", tableName: "Templates")
    }
    .accessibilityIdentifier(TemplatesAccessibilityID.repeatHasEnd)
    if let end = rule.end {
      DatePicker(
        selection: Binding(get: { end.date(in: .gmt) }, set: { change(rule, \.end, CivilDate($0, in: .gmt)) }), in: rule.start.date(in: .gmt)..., displayedComponents: .date
      ) {
        Text("Last day", tableName: "Templates")
      }
      .environment(\.timeZone, .gmt)
      .accessibilityIdentifier(TemplatesAccessibilityID.repeatEnd)
    }
  }

  private var container: PageContainer {
    guard let destination = shown.destination else { return .workspace }
    return destination.variant == .database ? .database(destination.id) : .page(destination.id)
  }

  private var place: some View {
    LabeledContent {
      Button {
        isChoosingPlace = true
      } label: {
        Text(verbatim: shown.destination.map { TemplateWords.pageTitle($0.title) } ?? String(localized: "Top of the workspace", table: "Templates")).lineLimit(1)
      }
      .accessibilityHint(Text("Changes where its pages go", tableName: "Templates"))
      .accessibilityIdentifier(TemplatesAccessibilityID.repeatPlace)
      .sheet(isPresented: $isChoosingPlace) {
        PlaceSheet(place: container, title: Text("Where Its Pages Go", tableName: "Templates")) { model.setDestination($0) }
      }
    } label: {
      Text("Pages go to", tableName: "Templates")
    }
  }

  /// What it made last and the days it is due on next.
  @ViewBuilder
  private func outlook(_ rule: RecurrenceRule) -> some View {
    let next = Array(sequence(first: model.today) { rule.next(after: $0) }.dropFirst().prefix(3))
    VStack(alignment: .leading, spacing: Spacing.space1) {
      Text("Next pages", tableName: "Templates").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      if next.isEmpty {
        rule.isPaused ? Text("None while it is paused", tableName: "Templates") : Text("None, since it has ended", tableName: "Templates")
      }
      ForEach(next, id: \.self) { day in Text(verbatim: TemplateWords.weekdayAndDay(day, from: model.today)) }
    }
    .shadowFont(.subheadline)
    .foregroundStyle(ShadowColor.textPrimary)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier(TemplatesAccessibilityID.repeatNext)
    if let item = shown.repeating, let page = item.page, let day = item.day {
      Button {
        model.window.navigator.push(.page(page.id))
      } label: {
        Label {
          Text(verbatim: RepeatingWords.made(from: template.name, on: day, today: model.today)).multilineTextAlignment(.leading)
        } icon: {
          PageIconView(icon: page.icon, variant: page.variant.known ?? .page)
        }
      }
      .accessibilityHint(Text("Opens the page", tableName: "Templates"))
      .accessibilityIdentifier(TemplatesAccessibilityID.repeatLast)
    } else if !rule.isPaused, let day = rule.latest(onOrBefore: model.today) {
      Button {
        model.makeDuePage(template)
      } label: {
        day == model.today
          ? Text("Make Today’s Page Now", tableName: "Templates") : Text("Make the Page of \(TemplateWords.day(day, from: model.today)) Now", tableName: "Templates")
      }
      .accessibilityIdentifier(TemplatesAccessibilityID.repeatMake)
    }
  }

  private func change<Value>(_ rule: RecurrenceRule, _ part: WritableKeyPath<RecurrenceRule, Value>, _ value: Value) {
    var rule = rule
    rule[keyPath: part] = value
    model.setRecurrence(rule)
  }

  private func setFrequency(_ frequency: RecurrenceFrequency?, _ rule: RecurrenceRule?) {
    guard frequency != rule?.frequency else { return }
    guard let frequency else { return model.setRecurrence(nil) }
    // The number and the days of one kind mean something else for another.
    model.setRecurrence(RecurrenceRule(frequency, start: rule?.start ?? model.today, end: rule?.end, isPaused: rule?.isPaused ?? false))
  }

  private func setStart(_ start: CivilDate, _ rule: RecurrenceRule) {
    var rule = rule
    rule.start = start
    if let end = rule.end, end < start { rule.end = start }
    model.setRecurrence(rule)
  }
}

/// The days of a week as seven toggles, in the order the owner's calendar shows them.
private struct WeekdayPicker: View {
  let days: Set<Int>
  let onChange: (Set<Int>) -> Void

  var body: some View {
    let (names, short) = (TemplateLanguage.device.weekdays, TemplateLanguage.device.shortWeekdays)
    ShadowFlowLayout(spacing: Spacing.space1, lineSpacing: Spacing.space1) {
      ForEach(DeviceWeek.days, id: \.self) { day in
        let isOn = days.contains(day)
        Button {
          let changed = days.symmetricDifference([day])
          if !changed.isEmpty { onChange(changed) }
        } label: {
          Text(verbatim: short[day - 1])
            .shadowFont(.footnote)
            .foregroundStyle(isOn ? ShadowColor.accentText : ShadowColor.textSecondary)
            .padding(.horizontal, Spacing.space2)
            .frame(minHeight: ShadowDensity.current == .touch ? ShadowMetrics.tapTarget : ShadowMetrics.rowMac)
            .background(isOn ? ShadowColor.accentSoft : ShadowColor.bgHover, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: names[day - 1]))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier(TemplatesAccessibilityID.weekday(day))
      }
    }
  }
}
