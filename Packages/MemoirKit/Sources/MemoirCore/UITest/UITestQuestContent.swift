import Foundation
import ShadowCore
import ShadowStore

enum UITestQuestContent {
  static func rescheduleCap(today: LocalDate, into timeline: inout UITestTimeline) throws(CalendarError) {
    let start = try UITestContent.day(today, -8)
    let reading = timeline.ids.record(.quest, "reading")
    let daily = try RecurrenceRule(frequency: .daily, startDate: start)
    let money = UITestMoney(home: UITestContent.euro, homeLimitMinor: UITestContent.homeLimitMinor, start: start)
    money.add(to: &timeline, settings: UITestContent.settings(scoredFrom: today), zone: MemoirUITestScenario.timeZoneIdentifier) { moment, transaction in
      try UITestContent.createQuest(reading, "Evening reading", .routine, at: 1140, minutes: 30, stat: .mind, recurrence: daily, issuer: moment.issuer, in: &transaction)
    }
    for offset in -8...(-1) {
      let date = try UITestContent.day(today, offset)
      guard offset >= -2 else {
        timeline.at(date, 1150) { moment, transaction in try moment.issuer.issue(.questComplete(Occurrence(quest: reading, date: date)), in: &transaction) }
        continue
      }
      timeline.at(date, 600) { moment, transaction in
        let move = try QuestReschedule(occurrence: Occurrence(quest: reading, date: date), toMinute: 1200)
        try moment.issuer.issue(.questReschedule(move), in: &transaction)
      }
      timeline.at(date, 1210) { moment, transaction in try moment.issuer.issue(.questComplete(Occurrence(quest: reading, date: date)), in: &transaction) }
    }
  }

  static func returner(today: LocalDate, into timeline: inout UITestTimeline) throws(CalendarError) {
    let start = try UITestContent.day(today, -11)
    let walk = timeline.ids.record(.quest, "walk")
    let stretch = timeline.ids.record(.quest, "stretch")
    let daily = try RecurrenceRule(frequency: .daily, startDate: start)
    let money = UITestMoney(home: UITestContent.euro, homeLimitMinor: UITestContent.homeLimitMinor, start: start)
    money.add(to: &timeline, settings: UITestContent.settings(scoredFrom: today), zone: MemoirUITestScenario.timeZoneIdentifier) { moment, transaction in
      try UITestContent.createQuest(walk, "Morning walk", .routine, at: 450, minutes: 30, stat: .body, recurrence: daily, issuer: moment.issuer, in: &transaction)
      try UITestContent.createQuest(stretch, "Evening stretch", .routine, at: 1230, minutes: 10, stat: .body, recurrence: daily, issuer: moment.issuer, in: &transaction)
    }
    for offset in -11...(-7) {
      let date = try UITestContent.day(today, offset)
      timeline.at(date, 480) { moment, transaction in try moment.issuer.issue(.questComplete(Occurrence(quest: walk, date: date)), in: &transaction) }
      guard offset >= -8 else { continue }
      timeline.at(date, 1235) { moment, transaction in try moment.issuer.issue(.questComplete(Occurrence(quest: stretch, date: date)), in: &transaction) }
    }
  }

  static func veteran(today: LocalDate, into timeline: inout UITestTimeline) throws(CalendarError) {
    let start = try UITestContent.day(today, -34)
    let walk = timeline.ids.record(.quest, "walk")
    let lines = timeline.ids.record(.quest, "lines")
    let daily = try RecurrenceRule(frequency: .daily, startDate: start)
    let money = UITestMoney(home: UITestContent.euro, homeLimitMinor: UITestContent.homeLimitMinor, start: start)
    money.add(to: &timeline, settings: UITestContent.settings(scoredFrom: today), zone: MemoirUITestScenario.timeZoneIdentifier) { moment, transaction in
      try UITestContent.createQuest(walk, "Evening walk", .routine, at: 1140, minutes: 30, stat: .body, recurrence: daily, issuer: moment.issuer, in: &transaction)
      try UITestContent.createQuest(lines, "Write three lines", .anchor, at: 1260, minutes: 10, stat: .mind, recurrence: daily, issuer: moment.issuer, in: &transaction)
    }
    for offset in -34...(-1) {
      let date = try UITestContent.day(today, offset)
      timeline.at(date, 1150) { moment, transaction in try moment.issuer.issue(.questComplete(Occurrence(quest: walk, date: date)), in: &transaction) }
      timeline.at(date, 1265) { moment, transaction in try moment.issuer.issue(.questComplete(Occurrence(quest: lines, date: date)), in: &transaction) }
    }
  }
}
