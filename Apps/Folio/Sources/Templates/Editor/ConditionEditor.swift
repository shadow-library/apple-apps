import FolioCore
import Foundation
import ShadowDesignSystem
import SwiftUI

/// When a section of a template stays in the page, as a sentence whose parts are menus. Nil always shows it.
struct ConditionEditor: View {
  @Binding var condition: TemplateCondition?
  let fields: [FormField]
  @Environment(FolioServices.self) private var services
  @FocusState private var isWriting: Bool

  var body: some View {
    ShadowFlowLayout(spacing: Spacing.space2, lineSpacing: Spacing.space2) {
      Text("Show", tableName: "Templates").shadowFont(.body).foregroundStyle(ShadowColor.textSecondary).frame(minHeight: Self.height).accessibilityHidden(true)
      subjectMenu
      if let condition {
        let subject = ConditionSubject(key: condition.key, fields: fields)
        let test = ConditionTest(condition, about: subject)
        testMenu(condition, subject, test)
        if test.needsValue { value(condition, of: subject) }
      }
    }
  }

  private static let height: CGFloat = ShadowDensity.current == .touch ? ShadowMetrics.controlTouchMd : ShadowMetrics.controlMacMd

  private func chip(_ text: Text) -> some View {
    HStack(spacing: Spacing.space1) {
      text.lineLimit(1)
      #if os(iOS)
        Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(ShadowColor.textTertiary)
      #endif
    }
  }

  private var subjectMenu: some View {
    let current = condition.map { ConditionSubject(key: $0.key, fields: fields) }
    let name = current.map { String(localized: "when \(ConditionWords.name(of: $0))", table: "Templates") } ?? String(localized: "Always", table: "Templates")
    return Menu {
      Group {
        ShadowMenuChoice(isSelected: condition == nil, identifier: TemplatesAccessibilityID.subjectChoice("always")) {
          condition = nil
        } title: {
          Text("Always", tableName: "Templates")
        }
        if !fields.isEmpty {
          Section {
            ForEach(fields) { field in subjectChoice(.question(field), current) }
          } header: {
            Text("Questions", tableName: "Templates")
          }
        }
        Section {
          subjectChoice(.weekday, current)
          subjectChoice(.title, current)
          subjectChoice(.parent, current)
          if case .other = current, let current { subjectChoice(current, current) }
        }
      }
      .shadowMenuContent()
    } label: {
      chip(Text(verbatim: name))
    }
    .shadowMenuButton()
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityLabel(Text("When it shows", tableName: "Templates"))
    .accessibilityValue(Text(verbatim: name))
    .accessibilityIdentifier(TemplatesAccessibilityID.conditionSubject)
  }

  private func subjectChoice(_ subject: ConditionSubject, _ current: ConditionSubject?) -> some View {
    ShadowMenuChoice(isSelected: subject == current, identifier: TemplatesAccessibilityID.subjectChoice(subject.key)) {
      guard subject != current else { return }
      condition = subject.start(weekday: TemplateLanguage.english.weekdays[services.day.today.isoWeekday - 1])
    } title: {
      Text(verbatim: ConditionWords.name(of: subject))
    }
  }

  private func testMenu(_ condition: TemplateCondition, _ subject: ConditionSubject, _ current: ConditionTest) -> some View {
    Menu {
      ForEach(subject.tests, id: \.self) { test in
        ShadowMenuChoice(isSelected: test == current, identifier: TemplatesAccessibilityID.testChoice(test.key)) {
          self.condition = test.condition(on: condition.key, value: condition.value.isEmpty ? subject.startingValue : condition.value)
        } title: {
          Text(verbatim: test.title)
        }
      }
      .shadowMenuContent()
    } label: {
      chip(Text(verbatim: current.title))
    }
    .shadowMenuButton()
    .accessibilityLabel(Text("How it is tested", tableName: "Templates"))
    .accessibilityValue(Text(verbatim: current.title))
    .accessibilityIdentifier(TemplatesAccessibilityID.conditionTest)
  }

  @ViewBuilder
  private func value(_ condition: TemplateCondition, of subject: ConditionSubject) -> some View {
    switch subject {
    case .weekday: weekday(condition)
    case .question(let field) where field.type == .choice: choices(field.choices, condition)
    case .question(let field) where field.type == .date:
      AnswerDateField(
        name: String(localized: "Compared with", table: "Templates"), value: Binding(get: { DateValue(condition.value) }, set: { set($0?.text ?? "", condition) }),
        today: services.day.today, identifier: TemplatesAccessibilityID.conditionValue
      )
      .frame(width: Self.fieldWidth)
    case .question(let field) where field.type == .number:
      line(Binding(get: { ConditionNumber.shown(condition.value) }, set: { set(ConditionNumber.stored($0), condition) }), isNumber: true)
    default: line(Binding(get: { condition.value }, set: { set($0, condition) }), isNumber: false)
    }
  }

  private static let fieldWidth: CGFloat = 200

  private func set(_ value: String, _ condition: TemplateCondition) { self.condition = TemplateCondition(key: condition.key, condition.comparison, value) }

  private func line(_ text: Binding<String>, isNumber: Bool) -> some View {
    TextField(text: text, prompt: (isNumber ? Text("Number", tableName: "Templates") : Text("Text", tableName: "Templates")).shadowPrompt()) {
      Text("Compared with", tableName: "Templates")
    }
    .labelsHidden()
    .focused($isWriting)
    #if os(iOS)
      .keyboardType(isNumber ? .numbersAndPunctuation : .default)
    #endif
    .shadowField(isFocused: isWriting, identifier: TemplatesAccessibilityID.conditionValue)
    .frame(width: Self.fieldWidth)
  }

  private func weekday(_ condition: TemplateCondition) -> some View {
    let (stored, shown) = (TemplateLanguage.english.weekdays, TemplateLanguage.device.weekdays)
    let current = ConditionWords.weekday(of: condition.value)
    return valueMenu(current.map { shown[$0] } ?? condition.value) {
      ForEach(DeviceWeek.days, id: \.self) { day in
        ShadowMenuChoice(isSelected: day - 1 == current, identifier: TemplatesAccessibilityID.valueChoice(stored[day - 1])) {
          set(stored[day - 1], condition)
        } title: {
          Text(verbatim: shown[day - 1])
        }
      }
    }
  }

  private func choices(_ choices: [String], _ condition: TemplateCondition) -> some View {
    valueMenu(condition.value) {
      ForEach(choices, id: \.self) { choice in
        ShadowMenuChoice(isSelected: choice == condition.value, identifier: TemplatesAccessibilityID.valueChoice(choice)) {
          set(choice, condition)
        } title: {
          Text(verbatim: choice)
        }
      }
    }
  }

  private func valueMenu(_ value: String, @ViewBuilder content: () -> some View) -> some View {
    Menu {
      content().shadowMenuContent()
    } label: {
      chip(value.isEmpty ? Text("Choose", tableName: "Templates") : Text(verbatim: value))
    }
    .shadowMenuButton()
    .accessibilityLabel(Text("Compared with", tableName: "Templates"))
    .accessibilityValue(Text(verbatim: value))
    .accessibilityIdentifier(TemplatesAccessibilityID.conditionValue)
  }
}

nonisolated extension DeviceWeek {
  /// ISO weekdays in the order the owner's calendar shows them.
  static var days: [Int] { (0..<7).map { (start - 1 + $0) % 7 + 1 } }
}

/// The same for a condition that a newer version may have written. That is replaced only by one that is chosen here; until then nothing is taken from the section.
struct StoredConditionEditor: View {
  @Binding var condition: StoredDraft<TemplateCondition>
  let fields: [FormField]
  @State private var isReplacing = false

  var body: some View {
    if condition.isNewer { NewerNote(consequence: Text("Until then the section always shows here.", tableName: "Templates")) }
    if condition.isNewer, !isReplacing {
      Button {
        isReplacing = true
      } label: {
        Text("Replace Condition", tableName: "Templates")
      }
      .buttonStyle(.shadowBordered)
      .accessibilityIdentifier(TemplatesAccessibilityID.conditionReplace)
    } else {
      ConditionEditor(condition: $condition.value, fields: fields)
    }
  }
}
