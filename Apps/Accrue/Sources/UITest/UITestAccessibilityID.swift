#if DEBUG
  import Foundation

  nonisolated enum UITestAccessibilityID {
    /// On the opening screen while a UI-test launch seeds its scenario, which takes seconds for the large vault.
    static let seedingPlaceholder = "accrue.uitest.seeding.placeholder"

    static let fixed = [seedingPlaceholder]
  }
#endif
