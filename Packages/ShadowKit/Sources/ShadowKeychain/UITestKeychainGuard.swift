#if DEBUG
  import Foundation
  import ShadowCore

  /// Debug builds only: a process given any `-ShadowUITest*` argument, whether or not its options parse, makes no keychain call at all, so a UI test never
  /// reaches the login keychain or iCloud Keychain, whichever store an app or the shell builds.
  enum UITestKeychainGuard {
    @TaskLocal static var arguments = ProcessInfo.processInfo.arguments

    static var isEnforced: Bool { arguments.contains { $0.hasPrefix(UITestLaunchOptions.flag) } }
  }
#endif
