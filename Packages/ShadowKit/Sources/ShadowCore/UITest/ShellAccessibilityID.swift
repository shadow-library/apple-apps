import Foundation

nonisolated public enum ShellAccessibilityID: String, Sendable, CaseIterable {
  case demoBanner = "shell.demo.banner"
  case demoTry = "shell.demo.try"
  case demoLeave = "shell.demo.leave"
  case demoFailureDismiss = "shell.demo.failure-dismiss"

  case providerPicker = "shell.provider-sheet.picker"
  case providerNotNow = "shell.provider-sheet.not-now"
  case useSavedKey = "shell.provider-sheet.use-saved-key"
  case tryDemo = "shell.provider-sheet.try-demo"

  case aiSettingsButton = "shell.ai-settings.button"
  case aiSettingsDone = "shell.ai-settings.done"
  case aiSettingsSyncLink = "shell.ai-settings.sync-link"
  case aiSettingsDemoNotice = "shell.ai-settings.demo-notice"
  case aiSettingsProviderPicker = "shell.ai-settings.provider-picker"
  case aiSettingsMissingKeyNotice = "shell.ai-settings.missing-key-notice"
  case aiSettingsMissingModelsNotice = "shell.ai-settings.missing-models-notice"
  case aiSettingsFailureDismiss = "shell.ai-settings.failure-dismiss"
  case aiSignInOpenRouter = "shell.ai-settings.sign-in-openrouter"
  case aiSignInFailure = "shell.ai-settings.sign-in-failure"
  case aiModelsFailure = "shell.ai-settings.models-failure"
  case aiModelsSave = "shell.ai-settings.models-save"
  case aiCapDailyField = "shell.ai-settings.cap-daily-field"
  case aiCapDailyIssue = "shell.ai-settings.cap-daily-issue"
  case aiCapMonthlyField = "shell.ai-settings.cap-monthly-field"
  case aiCapMonthlyIssue = "shell.ai-settings.cap-monthly-issue"
  case aiCapsSave = "shell.ai-settings.caps-save"
  case aiUnrestrictedField = "shell.ai-settings.unrestricted-field"
  case aiUnrestrictedIssue = "shell.ai-settings.unrestricted-issue"
  case aiUnrestrictedSave = "shell.ai-settings.unrestricted-save"

  case aiKeyField = "shell.ai-settings.key-field"
  case aiKeySave = "shell.ai-settings.key-save"
  case aiKeyRemove = "shell.ai-settings.key-remove"
  case aiKeyFailure = "shell.ai-settings.key-failure"
  case aiKeyUnverified = "shell.ai-settings.key-unverified"
  case aiKeySaveAnyway = "shell.ai-settings.key-save-anyway"
  case aiKeyReveal = "shell.ai-settings.key-reveal"
  case aiKeyUnreadable = "shell.ai-settings.key-unreadable"
  case aiModelField = "shell.ai-settings.model-field"
  case aiModelChoose = "shell.ai-settings.model-choose"
  case aiModelIssue = "shell.ai-settings.model-issue"
  case aiConsentRevoke = "shell.ai-settings.consent-revoke"

  case consentAllow = "shell.consent.allow"
  case consentDeny = "shell.consent.deny"
  case consentFailure = "shell.consent.failure"
  case consentContent = "shell.consent.content"
  case consentUnsupportedNotice = "shell.consent.unsupported-notice"

  case aboutPrivacyPolicy = "shell.about.privacy-policy"
  case aboutSupport = "shell.about.support"
  case aboutContact = "shell.about.contact"
  case aboutAcknowledgements = "shell.about.acknowledgements"
  case aboutDiagnostics = "shell.about.diagnostics"

  case diagnosticsDemoNotice = "shell.diagnostics.demo-notice"
  case diagnosticsPrepare = "shell.diagnostics.prepare"
  case diagnosticsTryAgain = "shell.diagnostics.try-again"
  case diagnosticsFailureNotice = "shell.diagnostics.failure-notice"
  case diagnosticsReady = "shell.diagnostics.ready"
  case diagnosticsSave = "shell.diagnostics.save"
  case diagnosticsShare = "shell.diagnostics.share"
  case diagnosticsSaveFailure = "shell.diagnostics.save-failure"
  case diagnosticsSummary = "shell.diagnostics.summary"
  case diagnosticsClear = "shell.diagnostics.clear"

  case syncStatusIndicator = "shell.sync-status.indicator"
  case syncKeysButtonOverview = "shell.sync-keys-button.overview"
  case syncKeysButtonPhraseSetup = "shell.sync-keys-button.phrase-setup"
  case syncKeysSheetDone = "shell.sync-keys-sheet.done"
  case syncSettingsButton = "shell.sync-settings-button.open"
  case syncSettingsSheetDone = "shell.sync-settings-sheet.done"

  case syncSettingsTeamlessNotice = "shell.sync-settings.teamless-notice"
  case syncSettingsWaitingNotice = "shell.sync-settings.waiting-notice"
  case syncSettingsWaitingOpen = "shell.sync-settings.waiting-open"
  case syncSettingsFailure = "shell.sync-settings.failure"
  case syncSettingsNotice = "shell.sync-settings.notice"
  case syncSettingsTurnOn = "shell.sync-settings.turn-on"
  case syncSettingsMove = "shell.sync-settings.move"
  case syncSettingsDisconnect = "shell.sync-settings.disconnect"
  case syncSettingsAbandonMove = "shell.sync-settings.abandon-move"
  case syncSettingsContinueMove = "shell.sync-settings.continue-move"
  case syncSettingsMoveNotice = "shell.sync-settings.move-notice"
  case syncSettingsFollowMove = "shell.sync-settings.follow-move"
  case syncSettingsStayHere = "shell.sync-settings.stay-here"
  case syncSettingsConfirmation = "shell.sync-settings.confirmation"
  case syncSettingsConfirmationCancel = "shell.sync-settings.confirmation-cancel"
  case syncSettingsConfirmationConfirm = "shell.sync-settings.confirmation-confirm"
  case syncSettingsKeys = "shell.sync-settings.keys"
  case syncOfferNotice = "shell.sync-offer.notice"
  case syncOfferSetUp = "shell.sync-offer.set-up"
  case syncOfferDecline = "shell.sync-offer.decline"

  case syncConnectFailure = "shell.sync-connect.failure"
  case syncConnectBack = "shell.sync-connect.back"
  case syncConnectCancel = "shell.sync-connect.cancel"
  case syncConnectDone = "shell.sync-connect.done"
  case syncConnectChooseFolder = "shell.sync-connect.choose-folder"
  case syncConnectCreate = "shell.sync-connect.create"
  case syncConnectJoin = "shell.sync-connect.join"
  case syncConnectDiscoveryFailure = "shell.sync-connect.discovery-failure"
  case syncConnectConditionalNotice = "shell.sync-connect.conditional-notice"
  case syncConnectMove = "shell.sync-connect.move"
  case syncConnectFinished = "shell.sync-connect.finished"
  case syncS3Addressing = "shell.sync-s3.addressing"
  case syncS3Secret = "shell.sync-s3.secret"
  case syncS3SecretIssue = "shell.sync-s3.secret-issue"
  case syncS3Submit = "shell.sync-s3.submit"
  case syncConnectProvider = "shell.sync-connect.provider"
  case syncS3Field = "shell.sync-s3.field"
  case syncS3FieldIssue = "shell.sync-s3.field-issue"

  case syncKeysFailure = "shell.sync-keys.failure"
  case syncKeysNotice = "shell.sync-keys.notice"
  case syncKeysEnterPhrase = "shell.sync-keys.enter-phrase"
  case syncKeysScan = "shell.sync-keys.scan"
  case syncKeysSetUpPhrase = "shell.sync-keys.set-up-phrase"
  case syncKeysNewPhrase = "shell.sync-keys.new-phrase"
  case syncKeysNewPhraseNotice = "shell.sync-keys.new-phrase-notice"
  case syncKeysNewPhraseCancel = "shell.sync-keys.new-phrase-cancel"
  case syncKeysNewPhraseConfirm = "shell.sync-keys.new-phrase-confirm"
  case syncKeysPhraseReplacedNotice = "shell.sync-keys.phrase-replaced-notice"
  case syncKeysSend = "shell.sync-keys.send"
  case syncKeysFlowFailure = "shell.sync-keys.flow-failure"
  case syncKeysFlowCancel = "shell.sync-keys.flow-cancel"
  case syncKeysFlowDone = "shell.sync-keys.flow-done"
  case syncKeysFlowFinished = "shell.sync-keys.flow-finished"
  case syncKeysFlowEnded = "shell.sync-keys.flow-ended"
  case syncKeysCopyCode = "shell.sync-keys.copy-code"
  case syncKeysToggleScan = "shell.sync-keys.toggle-scan"
  case syncKeysCodeField = "shell.sync-keys.code-field"
  case syncKeysAdd = "shell.sync-keys.add"
  case syncKeysOtherDeviceScanned = "shell.sync-keys.other-device-scanned"
  case syncKeysPastedField = "shell.sync-keys.pasted-field"
  case syncKeysPasteButton = "shell.sync-keys.paste-button"
  case syncKeysUsePasted = "shell.sync-keys.use-pasted"
  case syncKeysPhraseEditor = "shell.sync-keys.phrase-editor"
  case syncKeysRecover = "shell.sync-keys.recover"
  case syncKeysWroteDown = "shell.sync-keys.wrote-down"
  case syncKeysShowWordsAgain = "shell.sync-keys.show-words-again"
  case syncKeysSavePhrase = "shell.sync-keys.save-phrase"
  case syncKeysWordField = "shell.sync-keys.word-field"
  case syncKeysWordIssue = "shell.sync-keys.word-issue"
}

extension ShellAccessibilityID {
  public static let rowBases: [ShellAccessibilityID] = [
    .aiKeyField, .aiKeySave, .aiKeyRemove, .aiKeyFailure, .aiKeyUnverified, .aiKeySaveAnyway, .aiKeyReveal, .aiKeyUnreadable, .aiModelField, .aiModelChoose,
    .aiModelIssue, .aiConsentRevoke,
    .syncConnectProvider, .syncS3Field, .syncS3FieldIssue, .syncKeysWordField, .syncKeysWordIssue,
  ]

  public var id: String { rawValue }

  public func row(_ key: String) -> String {
    "\(rawValue).row.\(Self.normalized(key))"
  }

  public static func normalized(_ key: String) -> String {
    let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789-")
    let mapped = String(key.lowercased().map { allowed.contains($0) ? $0 : "-" })
    return mapped.isEmpty ? "empty" : mapped
  }
}
