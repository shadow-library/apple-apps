import Foundation

nonisolated enum OnboardingAccessibilityID {
  static let welcomeTitle = "folio.onboarding.welcome.title"
  static let welcomeStart = "folio.onboarding.welcome.start"
  static let storageOtherDevice = "folio.onboarding.storage.other-device"
  static let storageFailure = "folio.onboarding.storage.failure"
  static let storageTryAgain = "folio.onboarding.storage.try-again"
  static let arrivalLooking = "folio.onboarding.arrival.looking"
  static let arrivalNeedsKey = "folio.onboarding.arrival.needs-key"
  static let arrivalStuck = "folio.onboarding.arrival.stuck"
  static let arrivalPages = "folio.onboarding.arrival.pages"
  static let arrivalKeys = "folio.onboarding.arrival.keys"
  static let arrivalSettings = "folio.onboarding.arrival.settings"
  static let arrivalFailure = "folio.onboarding.arrival.failure"
  static let arrivalTryAgain = "folio.onboarding.arrival.try-again"
  static let arrivalOpenNow = "folio.onboarding.arrival.open-now"
  static let arrivalBack = "folio.onboarding.arrival.back"
  static let beginningTitle = "folio.onboarding.beginning.title"
  static let beginningStarter = "folio.onboarding.beginning.starter"
  static let beginningEmpty = "folio.onboarding.beginning.empty"
  static let beginningImport = "folio.onboarding.beginning.import"
  static let beginningRestore = "folio.onboarding.beginning.restore"
  static let beginningFailure = "folio.onboarding.beginning.failure"
  static let beginningBack = "folio.onboarding.beginning.back"
  static let phraseTitle = "folio.onboarding.phrase.title"
  static let phraseSetUp = "folio.onboarding.phrase.set-up"
  static let phraseNotNow = "folio.onboarding.phrase.not-now"

  static let fixed: [String] = [
    welcomeTitle, welcomeStart, storageOtherDevice, storageFailure, storageTryAgain, arrivalLooking, arrivalNeedsKey, arrivalStuck, arrivalPages, arrivalKeys, arrivalSettings,
    arrivalFailure, arrivalTryAgain, arrivalOpenNow, arrivalBack, beginningTitle, beginningStarter, beginningEmpty, beginningImport, beginningRestore, beginningFailure,
    beginningBack, phraseTitle, phraseSetUp, phraseNotNow,
  ]
}
