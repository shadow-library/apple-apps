#if DEBUG
  import Foundation
  import ShadowCore

  /// Debug builds only: a process given any `-ShadowUITest*` argument, whether or not its options parse, or the `.uitest` bundle run other than as a test
  /// host, makes no keychain call at all, so a UI test never reaches the login keychain or iCloud Keychain, whichever store an app or the shell builds.
  enum UITestKeychainGuard {
    @TaskLocal static var process = UITestProcess.current

    static var isEnforced: Bool { process.isolatesOwnerData }
  }
#endif
