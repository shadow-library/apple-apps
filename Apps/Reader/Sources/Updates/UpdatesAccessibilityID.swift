import Foundation

nonisolated enum UpdatesAccessibilityID {
  static let updateAll = "reader.updates.list.update-all"
  static let cancelAll = "reader.updates.list.cancel"
  static let checkNow = "reader.updates.list.check-now"
  static let checking = "reader.updates.list.checking"
  static let loading = "reader.updates.list.loading"
  static let failed = "reader.updates.list.failed"
  static let retryList = "reader.updates.list.retry-list"
  static let empty = "reader.updates.list.empty"
  static let checkFailed = "reader.updates.list.check-failed"
  static let lastChecked = "reader.updates.list.last-checked"
  static let footnote = "reader.updates.list.footnote"
  static let alertOK = "reader.updates.alert.ok"

  static let sheetConfirm = "reader.updates.sheet.confirm"
  static let sheetCancel = "reader.updates.sheet.cancel"
  static let sheetBytes = "reader.updates.sheet.bytes"
  static let sheetMetered = "reader.updates.sheet.metered"
  static let sheetLimit = "reader.updates.sheet.limit"
  static let sheetReplaces = "reader.updates.sheet.replaces"
  static let sheetNumberIdentity = "reader.updates.sheet.number-identity"
  static let sheetNothing = "reader.updates.sheet.nothing"

  static let replaceConfirm = "reader.updates.replace.confirm"
  static let replaceCancel = "reader.updates.replace.cancel"
  static let unfollowConfirm = "reader.updates.unfollow.confirm"
  static let unfollowCancel = "reader.updates.unfollow.cancel"

  static let banner = "reader.updates.banner.card"
  static let bannerUpdate = "reader.updates.banner.update"
  static let bannerProgress = "reader.updates.banner.progress"
  static let bannerFailure = "reader.updates.banner.failure"
  static let bannerRetry = "reader.updates.banner.retry"

  static let novelRowBase = "reader.updates.list.novel"
  static let sectionBase = "reader.updates.list.section"
  static let stateBase = "reader.updates.list.state"
  static let updateBase = "reader.updates.list.update"
  static let downloadBase = "reader.updates.list.download"
  static let replaceBase = "reader.updates.list.replace"
  static let unfollowBase = "reader.updates.list.unfollow"
  static let retryBase = "reader.updates.list.retry"
  static let progressBase = "reader.updates.list.progress"
  static let failureBase = "reader.updates.list.failure"
  static let sourceFailureBase = "reader.updates.list.source-failure"
  static let openBase = "reader.updates.list.open"

  static func novelRow(novel: String) -> String { "\(novelRowBase).row.\(RowKey.make(novel))" }
  static func section(_ key: String) -> String {
    "\(sectionBase).row.\(key.unicodeScalars.map { CharacterSet.uppercaseLetters.contains($0) ? "-" + String($0).lowercased() : String($0) }.joined())"
  }
  static func state(novel: String) -> String { "\(stateBase).row.\(RowKey.make(novel))" }
  static func update(novel: String) -> String { "\(updateBase).row.\(RowKey.make(novel))" }
  static func download(novel: String) -> String { "\(downloadBase).row.\(RowKey.make(novel))" }
  static func replace(novel: String) -> String { "\(replaceBase).row.\(RowKey.make(novel))" }
  static func unfollow(novel: String) -> String { "\(unfollowBase).row.\(RowKey.make(novel))" }
  static func retry(novel: String) -> String { "\(retryBase).row.\(RowKey.make(novel))" }
  static func progress(novel: String) -> String { "\(progressBase).row.\(RowKey.make(novel))" }
  static func failure(novel: String) -> String { "\(failureBase).row.\(RowKey.make(novel))" }
  static func open(novel: String) -> String { "\(openBase).row.\(RowKey.make(novel))" }
  static func sourceFailure(_ source: UUID) -> String { "\(sourceFailureBase).row.\(RowKey.make(source))" }

  static let fixed: [String] = [
    updateAll,
    cancelAll,
    checkNow,
    checking,
    loading,
    failed,
    retryList,
    empty,
    checkFailed,
    lastChecked,
    footnote,
    alertOK,
    sheetConfirm,
    sheetCancel,
    sheetBytes,
    sheetMetered,
    sheetLimit,
    sheetReplaces,
    sheetNumberIdentity,
    sheetNothing,
    replaceConfirm,
    replaceCancel,
    unfollowConfirm,
    unfollowCancel,
    banner,
    bannerUpdate,
    bannerProgress,
    bannerFailure,
    bannerRetry,
  ]
}
