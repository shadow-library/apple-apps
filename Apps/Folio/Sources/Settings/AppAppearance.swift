import ShadowAppShell
import SwiftUI

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

/// Whether the app is light or dark, or follows the device. A choice about this device, never synced.
nonisolated enum AppAppearance: String, CaseIterable {
  case system, light, dark

  static let key = "com.shadow.apps.folio.appearance"

  var title: LocalizedStringResource {
    switch self {
    case .system: LocalizedStringResource("System", table: "Settings")
    case .light: LocalizedStringResource("Light", table: "Settings")
    case .dark: LocalizedStringResource("Dark", table: "Settings")
    }
  }
}

extension View {
  /// Gives the window the owner’s choice. It is set on the window itself, so that its sheets and menus follow at once, also back to what the device has.
  func appAppearance() -> some View { modifier(AppearanceModifier()) }
}

private struct AppearanceModifier: ViewModifier {
  @AppStorage(AppAppearance.key) private var chosen = AppAppearance.system

  func body(content: Content) -> some View {
    #if DEBUG
      let appearance = UITestMode.current == nil ? chosen : nil
    #else
      let appearance: AppAppearance? = chosen
    #endif
    #if os(macOS)
      content.onChange(of: appearance, initial: true) { _, appearance in if let appearance { NSApplication.shared.appearance = appearance.named } }
    #else
      content.background { if let appearance { WindowStyle(style: appearance.style).frame(width: 0, height: 0).accessibilityHidden(true) } }
    #endif
  }
}

#if os(macOS)
  extension AppAppearance {
    fileprivate var named: NSAppearance? {
      switch self {
      case .system: nil
      case .light: NSAppearance(named: .aqua)
      case .dark: NSAppearance(named: .darkAqua)
      }
    }
  }
#else
  extension AppAppearance {
    fileprivate var style: UIUserInterfaceStyle {
      switch self {
      case .system: .unspecified
      case .light: .light
      case .dark: .dark
      }
    }
  }

  private struct WindowStyle: UIViewRepresentable {
    let style: UIUserInterfaceStyle

    func makeUIView(context: Context) -> WindowStyleView { WindowStyleView(style: style) }
    func updateUIView(_ view: WindowStyleView, context: Context) { view.style = style }
  }

  private final class WindowStyleView: UIView {
    var style: UIUserInterfaceStyle { didSet { apply() } }

    init(style: UIUserInterfaceStyle) {
      self.style = style
      super.init(frame: .zero)
      isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      apply()
    }

    private func apply() {
      guard let window, window.overrideUserInterfaceStyle != style else { return }
      window.overrideUserInterfaceStyle = style
    }
  }
#endif
