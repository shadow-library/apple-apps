import Foundation

nonisolated enum SettingsAccessibilityID {
  static let placeholderTitle = "reader.settings.placeholder.title"

  static let appearance = "reader.settings.home.appearance"
  static let readingDefaults = "reader.settings.home.reading-defaults"
  static let sources = "reader.settings.home.sources"
  static let updates = "reader.settings.home.updates"
  static let storage = "reader.settings.home.storage"
  static let sync = "reader.settings.home.sync"
  static let about = "reader.settings.home.about"
  static let homeFailed = "reader.settings.home.failed"

  static let checksInBackground = "reader.settings.updates.background"
  static let wifiOnly = "reader.settings.updates.wifi-only"
  static let notifies = "reader.settings.updates.notify"
  static let notificationsDenied = "reader.settings.updates.notifications-denied"
  static let downloadsAutomatically = "reader.settings.updates.auto-download"
  static let downloadLimit = "reader.settings.updates.download-limit"
  static let followedEmpty = "reader.settings.updates.followed-empty"
  static let updatesFailed = "reader.settings.updates.failed"
  static let updatesAlertOK = "reader.settings.updates.alert-ok"

  static let sourcesAdd = "reader.settings.sources.add"
  static let sourcesEmpty = "reader.settings.sources.empty"
  static let sourcesEmptyAdd = "reader.settings.sources.empty-add"
  static let sourcesLoading = "reader.settings.sources.loading"
  static let sourcesFailed = "reader.settings.sources.failed"
  static let sourcesPrivacy = "reader.settings.sources.privacy"

  static let sourceName = "reader.settings.source.name"
  static let sourceSaveName = "reader.settings.source.save-name"
  static let sourceAddress = "reader.settings.source.address"
  static let sourceHost = "reader.settings.source.host"
  static let sourceCount = "reader.settings.source.count"
  static let sourceContact = "reader.settings.source.contact"
  static let sourceLastRefreshed = "reader.settings.source.last-refreshed"
  static let sourceRefresh = "reader.settings.source.refresh"
  static let sourceRefreshing = "reader.settings.source.refreshing"
  static let sourceRefreshFailure = "reader.settings.source.refresh-failure"
  static let sourceOpenInBrowse = "reader.settings.source.open-in-browse"
  static let sourceTokenStatus = "reader.settings.source.token-status"
  static let sourceToken = "reader.settings.source.token"
  static let sourceTokenError = "reader.settings.source.token-error"
  static let sourceSaveToken = "reader.settings.source.save-token"
  static let sourceRemoveToken = "reader.settings.source.remove-token"
  static let sourceRemove = "reader.settings.source.remove"
  static let sourceRemoveConfirm = "reader.settings.source.remove-confirm"
  static let sourceRemoveCancel = "reader.settings.source.remove-cancel"
  static let sourceMissing = "reader.settings.source.missing"
  static let sourceAlertOK = "reader.settings.source.alert-ok"

  static let addAddress = "reader.settings.add-catalog.address"
  static let addAddressError = "reader.settings.add-catalog.address-error"
  static let addName = "reader.settings.add-catalog.name"
  static let addToken = "reader.settings.add-catalog.token"
  static let addTokenError = "reader.settings.add-catalog.token-error"
  static let addTest = "reader.settings.add-catalog.test"
  static let addTesting = "reader.settings.add-catalog.testing"
  static let addTestResult = "reader.settings.add-catalog.test-result"
  static let addTestFailure = "reader.settings.add-catalog.test-failure"
  static let addFailure = "reader.settings.add-catalog.failure"
  static let addPrivacy = "reader.settings.add-catalog.privacy"
  static let addConfirm = "reader.settings.add-catalog.confirm"
  static let addCancel = "reader.settings.add-catalog.cancel"

  static let sourceRowBase = "reader.settings.sources.source"
  static let followedRowBase = "reader.settings.updates.followed"
  static let downloadLimitOptionBase = "reader.settings.updates.download-limit-option"
  static let appearanceOptionBase = "reader.settings.home.appearance-option"

  static func sourceRow(_ source: UUID) -> String { "\(sourceRowBase).row.\(RowKey.make(source))" }
  static func followedRow(novel: String) -> String { "\(followedRowBase).row.\(RowKey.make(novel))" }
  static func downloadLimitOption(_ bytes: Int) -> String { "\(downloadLimitOptionBase).row.\(bytes)" }
  static func appearanceOption(_ theme: String) -> String { "\(appearanceOptionBase).row.\(theme)" }

  static let fixed: [String] = [
    placeholderTitle,
    appearance,
    readingDefaults,
    sources,
    updates,
    storage,
    sync,
    about,
    homeFailed,
    checksInBackground,
    wifiOnly,
    notifies,
    notificationsDenied,
    downloadsAutomatically,
    downloadLimit,
    followedEmpty,
    updatesFailed,
    updatesAlertOK,
    sourcesAdd,
    sourcesEmpty,
    sourcesEmptyAdd,
    sourcesLoading,
    sourcesFailed,
    sourcesPrivacy,
    sourceName,
    sourceSaveName,
    sourceAddress,
    sourceHost,
    sourceCount,
    sourceContact,
    sourceLastRefreshed,
    sourceRefresh,
    sourceRefreshing,
    sourceRefreshFailure,
    sourceOpenInBrowse,
    sourceTokenStatus,
    sourceToken,
    sourceTokenError,
    sourceSaveToken,
    sourceRemoveToken,
    sourceRemove,
    sourceRemoveConfirm,
    sourceRemoveCancel,
    sourceMissing,
    sourceAlertOK,
    addAddress,
    addAddressError,
    addName,
    addToken,
    addTokenError,
    addTest,
    addTesting,
    addTestResult,
    addTestFailure,
    addFailure,
    addPrivacy,
    addConfirm,
    addCancel,
  ]
}
