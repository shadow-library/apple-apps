import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

@main
struct ReaderApp: App {
  init() {
    #if DEBUG
      UITestMode.validateLaunch()
      ReaderUITestMode.validateScenario()
    #endif
  }

  var body: some Scene {
    WindowGroup {
      ReaderRootView()
        .shadowTheme()
        .appDefaults(.reader)
        #if os(macOS)
          .frame(minWidth: 800, minHeight: 560)
        #endif
    }
  }
}
