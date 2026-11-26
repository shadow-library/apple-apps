import ShadowCore
import SwiftUI

#if DEBUG && canImport(UIKit) && !os(watchOS)
  import UIKit
#endif

extension View {
  /// The launch's appearance and, with animations off, no SwiftUI animations, under a UI test in a Debug build; nothing otherwise.
  public func uiTestPresentation() -> some View {
    modifier(UITestPresentation())
  }
}

private struct UITestPresentation: ViewModifier {
  @ViewBuilder
  func body(content: Content) -> some View {
    #if DEBUG
      if let mode = UITestMode.current {
        content.preferredColorScheme(mode.colorScheme).transaction { transaction in
          guard mode.options.animations == .off else { return }
          transaction.disablesAnimations = true
          transaction.animation = nil
        }
      } else {
        content
      }
    #else
      content
    #endif
  }
}

#if DEBUG
  extension UITestMode {
    nonisolated public var colorScheme: ColorScheme? {
      switch options.appearance {
      case .light: .light
      case .dark: .dark
      case nil: nil
      }
    }

    /// Call once at launch, before the first window. AppKit has no switch for every animation, so on the Mac only window animations stop here (in the
    /// process's registration domain, which is never saved) and SwiftUI's through `uiTestPresentation()`.
    @MainActor
    public func applyLaunchSettings() {
      guard options.animations == .off else { return }
      #if os(macOS)
        UserDefaults.standard.register(defaults: ["NSAutomaticWindowAnimationsEnabled": false])
      #elseif canImport(UIKit) && !os(watchOS)
        UIView.setAnimationsEnabled(false)
      #endif
    }
  }
#endif
