import Foundation

nonisolated enum SettingsAccessibilityID {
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
  static let openNotificationSettings = "reader.settings.updates.open-notification-settings"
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
  static let sourceProviderBase = "reader.settings.source.provider"
  static let sourceJurisdiction = "reader.settings.source.jurisdiction"
  static let sourceBucket = "reader.settings.source.bucket"
  static let sourceRepository = "reader.settings.source.repository"
  static let sourceBranch = "reader.settings.source.branch"
  static let sourceFolder = "reader.settings.source.folder"
  static let sourceCount = "reader.settings.source.count"
  static let sourceContact = "reader.settings.source.contact"
  static let sourceLastRefreshed = "reader.settings.source.last-refreshed"
  static let sourceRefresh = "reader.settings.source.refresh"
  static let sourceRefreshing = "reader.settings.source.refreshing"
  static let sourceRefreshFailure = "reader.settings.source.refresh-failure"
  static let sourceOpenInBrowse = "reader.settings.source.open-in-browse"
  static let sourceTokenStatus = "reader.settings.source.token-status"
  static let sourceElsewhere = "reader.settings.source.elsewhere"
  static let sourceToken = "reader.settings.source.token"
  static let sourceTokenError = "reader.settings.source.token-error"
  static let sourceSaveToken = "reader.settings.source.save-token"
  static let sourceRemoveToken = "reader.settings.source.remove-token"
  static let sourceAccess = "reader.settings.source.access"
  static let sourceRegion = "reader.settings.source.region"
  static let sourceRegionError = "reader.settings.source.region-error"
  static let sourceKeyID = "reader.settings.source.key-id"
  static let sourceKeyIDError = "reader.settings.source.key-id-error"
  static let sourceKeyIDHint = "reader.settings.source.key-id-hint"
  static let sourceSecret = "reader.settings.source.secret-key"
  static let sourceSecretError = "reader.settings.source.secret-key-error"
  static let sourceStillNeeded = "reader.settings.source.still-needed"
  static let sourceSaveKeys = "reader.settings.source.save-keys"
  static let sourceRemove = "reader.settings.source.remove"
  static let sourceRemoveAccessConfirm = "reader.settings.source.remove-access-confirm"
  static let sourceRemoveAccessCancel = "reader.settings.source.remove-access-cancel"
  static let sourceRemoveConfirm = "reader.settings.source.remove-confirm"
  static let sourceRemoveCancel = "reader.settings.source.remove-cancel"
  static let sourceMissing = "reader.settings.source.missing"
  static let sourceAlertOK = "reader.settings.source.alert-ok"

  static let addAddress = "reader.settings.add-catalog.address"
  static let addAddressError = "reader.settings.add-catalog.address-error"
  static let addName = "reader.settings.add-catalog.name"
  static let addToken = "reader.settings.add-catalog.token"
  static let addTokenError = "reader.settings.add-catalog.token-error"
  static let addAccess = "reader.settings.add-catalog.access"
  static let addProvider = "reader.settings.add-catalog.provider"
  static let addRegion = "reader.settings.add-catalog.region"
  static let addRegionError = "reader.settings.add-catalog.region-error"
  static let addAccount = "reader.settings.add-catalog.account"
  static let addAccountError = "reader.settings.add-catalog.account-error"
  static let addAccountHint = "reader.settings.add-catalog.account-hint"
  static let addJurisdiction = "reader.settings.add-catalog.jurisdiction"
  static let addJurisdictionHint = "reader.settings.add-catalog.jurisdiction-hint"
  static let addEndpoint = "reader.settings.add-catalog.endpoint"
  static let addEndpointError = "reader.settings.add-catalog.endpoint-error"
  static let addBucket = "reader.settings.add-catalog.bucket"
  static let addBucketError = "reader.settings.add-catalog.bucket-error"
  static let addAddressing = "reader.settings.add-catalog.addressing"
  static let addFolder = "reader.settings.add-catalog.folder"
  static let addFolderError = "reader.settings.add-catalog.folder-error"
  static let addOwner = "reader.settings.add-catalog.owner"
  static let addOwnerError = "reader.settings.add-catalog.owner-error"
  static let addRepository = "reader.settings.add-catalog.repository"
  static let addRepositoryError = "reader.settings.add-catalog.repository-error"
  static let addRepositoryAdvice = "reader.settings.add-catalog.repository-advice"
  static let addBranch = "reader.settings.add-catalog.branch"
  static let addBranchError = "reader.settings.add-catalog.branch-error"
  static let addKeyID = "reader.settings.add-catalog.key-id"
  static let addKeyIDError = "reader.settings.add-catalog.key-id-error"
  static let addKeyIDHint = "reader.settings.add-catalog.key-id-hint"
  static let addSecret = "reader.settings.add-catalog.secret-key"
  static let addSecretError = "reader.settings.add-catalog.secret-key-error"
  static let addKeyAdvice = "reader.settings.add-catalog.key-advice"
  static let addTokenAdvice = "reader.settings.add-catalog.token-advice"
  static let addStillNeeded = "reader.settings.add-catalog.still-needed"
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
  static let sourceAccessOptionBase = "reader.settings.source.access-option"
  static let addAccessOptionBase = "reader.settings.add-catalog.access-option"
  static let addProviderOptionBase = "reader.settings.add-catalog.provider-option"
  static let addJurisdictionOptionBase = "reader.settings.add-catalog.jurisdiction-option"
  static let addAddressingOptionBase = "reader.settings.add-catalog.addressing-option"

  static func sourceRow(_ source: UUID) -> String { "\(sourceRowBase).row.\(RowKey.make(source))" }
  static func followedRow(novel: String) -> String { "\(followedRowBase).row.\(RowKey.make(novel))" }
  static func downloadLimitOption(_ bytes: Int) -> String { "\(downloadLimitOptionBase).row.\(bytes)" }
  static func appearanceOption(_ theme: String) -> String { "\(appearanceOptionBase).row.\(theme)" }
  static func sourceProvider(_ provider: String) -> String { "\(sourceProviderBase).row.\(provider)" }
  static func sourceAccessOption(_ kind: String) -> String { "\(sourceAccessOptionBase).row.\(kind)" }
  static func addAccessOption(_ access: String) -> String { "\(addAccessOptionBase).row.\(access)" }
  static func addProviderOption(_ provider: String) -> String { "\(addProviderOptionBase).row.\(provider)" }
  static func addJurisdictionOption(_ jurisdiction: String) -> String { "\(addJurisdictionOptionBase).row.\(jurisdiction)" }
  static func addAddressingOption(_ style: String) -> String { "\(addAddressingOptionBase).row.\(style)" }

  static let fixed: [String] = [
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
    openNotificationSettings,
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
    sourceJurisdiction,
    sourceBucket,
    sourceRepository,
    sourceBranch,
    sourceFolder,
    sourceCount,
    sourceContact,
    sourceLastRefreshed,
    sourceRefresh,
    sourceRefreshing,
    sourceRefreshFailure,
    sourceOpenInBrowse,
    sourceTokenStatus,
    sourceElsewhere,
    sourceToken,
    sourceTokenError,
    sourceSaveToken,
    sourceRemoveToken,
    sourceAccess,
    sourceRegion,
    sourceRegionError,
    sourceKeyID,
    sourceKeyIDError,
    sourceKeyIDHint,
    sourceSecret,
    sourceSecretError,
    sourceStillNeeded,
    sourceSaveKeys,
    sourceRemove,
    sourceRemoveAccessConfirm,
    sourceRemoveAccessCancel,
    sourceRemoveConfirm,
    sourceRemoveCancel,
    sourceMissing,
    sourceAlertOK,
    addAddress,
    addAddressError,
    addName,
    addToken,
    addTokenError,
    addAccess,
    addProvider,
    addRegion,
    addRegionError,
    addAccount,
    addAccountError,
    addAccountHint,
    addJurisdiction,
    addJurisdictionHint,
    addEndpoint,
    addEndpointError,
    addBucket,
    addBucketError,
    addAddressing,
    addFolder,
    addFolderError,
    addOwner,
    addOwnerError,
    addRepository,
    addRepositoryError,
    addRepositoryAdvice,
    addBranch,
    addBranchError,
    addKeyID,
    addKeyIDError,
    addKeyIDHint,
    addSecret,
    addSecretError,
    addKeyAdvice,
    addTokenAdvice,
    addStillNeeded,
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
