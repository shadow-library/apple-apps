import Foundation

nonisolated enum AskAccessibilityID {
  static let loadFailure = "memoir.ask.board.load-failure"
  static let retry = "memoir.ask.board.retry"
  static let providerCallout = "memoir.ask.provider.callout"
  static let providerSettings = "memoir.ask.provider.settings"
  static let providerRecheck = "memoir.ask.provider.recheck"
  static let providerDemo = "memoir.ask.provider.demo"
  static let question = "memoir.ask.composer.question"
  static let submit = "memoir.ask.composer.submit"
  static let consentNote = "memoir.ask.composer.consent-note"
  static let clear = "memoir.ask.composer.clear"
  static let notice = "memoir.ask.notice.banner"
  static let noticeFailure = "memoir.ask.notice.failure"
  static let activeCard = "memoir.ask.active.card"
  static let activeStatus = "memoir.ask.active.status"
  static let activeStop = "memoir.ask.active.stop"
  static let activeRetry = "memoir.ask.active.retry"
  static let spendCard = "memoir.ask.spend.card"
  static let spendCap = "memoir.ask.spend.cap"
  static let historyToggle = "memoir.ask.history.toggle"
  static let scheduleCard = "memoir.ask.schedule.card"
  static let scheduleQuestion = "memoir.ask.schedule.question"
  static let scheduleTime = "memoir.ask.schedule.time"
  static let scheduleSet = "memoir.ask.schedule.set"
  static let scheduleChange = "memoir.ask.schedule.change"
  static let scheduleTurnOff = "memoir.ask.schedule.turn-off"
  static let scheduleSave = "memoir.ask.schedule.save"
  static let scheduleCancel = "memoir.ask.schedule.cancel"
  static let noticeCallout = "memoir.ask.notice.callout"

  static let fixed: [String] = [
    loadFailure, retry, providerCallout, providerSettings, providerRecheck, providerDemo, question, submit, consentNote, clear, notice, noticeFailure, activeCard,
    activeStatus, activeStop, activeRetry, spendCard, spendCap, historyToggle, scheduleCard, scheduleQuestion, scheduleTime, scheduleSet, scheduleChange,
    scheduleTurnOff, scheduleSave, scheduleCancel,
    noticeCallout,
  ]

  static func consent(_ key: String) -> String { "memoir.ask.consent.\(slug(key))" }
  static func result(_ key: String) -> String { "memoir.ask.result.row.\(slug(key))" }
  static func suggestion(_ key: String) -> String { "memoir.ask.suggestion.row.\(slug(key))" }
  static func history(_ key: String) -> String { "memoir.ask.history.row.\(slug(key))" }

  private static func slug(_ key: String) -> String {
    String(String.UnicodeScalarView(key.lowercased().unicodeScalars.map { ("a"..."z").contains($0) || ("0"..."9").contains($0) ? $0 : "-" }))
  }
}
