import Foundation

nonisolated enum AskAccessibilityID {
  static let loadFailure = "accrue.ask.board.load-failure"
  static let retry = "accrue.ask.board.retry"
  static let providerCallout = "accrue.ask.provider.callout"
  static let providerSettings = "accrue.ask.provider.settings"
  static let providerRecheck = "accrue.ask.provider.recheck"
  static let providerDemo = "accrue.ask.provider.demo"
  static let question = "accrue.ask.composer.question"
  static let submit = "accrue.ask.composer.submit"
  static let consentNote = "accrue.ask.composer.consent-note"
  static let consent = "accrue.ask.consent.call"
  static let clear = "accrue.ask.composer.clear"
  static let notice = "accrue.ask.notice.banner"
  static let noticeFailure = "accrue.ask.notice.failure"
  static let activeCard = "accrue.ask.active.card"
  static let activeStatus = "accrue.ask.active.status"
  static let activeStop = "accrue.ask.active.stop"
  static let activeRetry = "accrue.ask.active.retry"
  static let spendCard = "accrue.ask.spend.card"
  static let spendCap = "accrue.ask.spend.cap"
  static let historyToggle = "accrue.ask.history.toggle"
  static let scheduleCard = "accrue.ask.schedule.card"
  static let scheduleQuestion = "accrue.ask.schedule.question"
  static let scheduleTime = "accrue.ask.schedule.time"
  static let scheduleConsentNote = "accrue.ask.schedule.consent-note"
  static let scheduleSet = "accrue.ask.schedule.set"
  static let scheduleChange = "accrue.ask.schedule.change"
  static let scheduleTurnOff = "accrue.ask.schedule.turn-off"
  static let scheduleSave = "accrue.ask.schedule.save"
  static let scheduleCancel = "accrue.ask.schedule.cancel"
  static let noticeCallout = "accrue.ask.notice.callout"

  static let fixed: [String] = [
    loadFailure, retry, providerCallout, providerSettings, providerRecheck, providerDemo, question, submit, consentNote, consent, clear, notice, noticeFailure, activeCard,
    activeStatus, activeStop, activeRetry, spendCard, spendCap, historyToggle, scheduleCard, scheduleQuestion, scheduleTime, scheduleConsentNote, scheduleSet,
    scheduleChange, scheduleTurnOff, scheduleSave, scheduleCancel,
    noticeCallout,
  ]

  static func result(_ key: String) -> String { "accrue.ask.result.row.\(slug(key))" }
  static func suggestion(_ key: String) -> String { "accrue.ask.suggestion.row.\(slug(key))" }
  static func history(_ key: String) -> String { "accrue.ask.history.row.\(slug(key))" }

  private static func slug(_ key: String) -> String {
    String(String.UnicodeScalarView(key.lowercased().unicodeScalars.map { ("a"..."z").contains($0) || ("0"..."9").contains($0) ? $0 : "-" }))
  }
}
