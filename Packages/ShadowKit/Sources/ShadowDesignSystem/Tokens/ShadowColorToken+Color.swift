import SwiftUI

#if canImport(UIKit)
  import UIKit
#elseif canImport(AppKit)
  import AppKit
#endif

nonisolated extension ShadowColorToken {
  public var color: Color {
    let isConstant = light == dark && lightIncreased == light && darkIncreased == dark
    return isConstant ? Color(light) : Color(light: light, dark: dark, lightIncreased: lightIncreased, darkIncreased: darkIncreased)
  }

  public func rgba(for colorScheme: ColorScheme, increasedContrast: Bool = false) -> ShadowRGBA {
    switch (colorScheme, increasedContrast) {
    case (.dark, false): dark
    case (.dark, true): darkIncreased
    case (_, false): light
    case (_, true): lightIncreased
    }
  }
}

nonisolated extension Color {
  init(_ rgba: ShadowRGBA) {
    self.init(.sRGB, red: rgba.red, green: rgba.green, blue: rgba.blue, opacity: rgba.alpha)
  }

  init(light: ShadowRGBA, dark: ShadowRGBA, lightIncreased: ShadowRGBA? = nil, darkIncreased: ShadowRGBA? = nil) {
    #if os(watchOS)
      // watchOS has no light appearance and no dynamic UIColor provider.
      self.init(darkIncreased ?? dark)
    #elseif canImport(UIKit)
      self.init(
        uiColor: UIColor { traits in
          let isIncreased = traits.accessibilityContrast == .high
          if traits.userInterfaceStyle == .dark { return UIColor(isIncreased ? darkIncreased ?? dark : dark) }
          return UIColor(isIncreased ? lightIncreased ?? light : light)
        })
    #elseif canImport(AppKit)
      self.init(
        nsColor: NSColor(name: nil) { appearance in
          let match = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
          switch match {
          case .darkAqua: return NSColor(dark)
          case .accessibilityHighContrastAqua: return NSColor(lightIncreased ?? light)
          case .accessibilityHighContrastDarkAqua: return NSColor(darkIncreased ?? dark)
          default: return NSColor(light)
          }
        })
    #endif
  }
}

#if canImport(UIKit) && !os(watchOS)
  nonisolated extension UIColor {
    fileprivate convenience init(_ rgba: ShadowRGBA) {
      self.init(red: rgba.red, green: rgba.green, blue: rgba.blue, alpha: rgba.alpha)
    }
  }
#elseif canImport(AppKit)
  nonisolated extension NSColor {
    fileprivate convenience init(_ rgba: ShadowRGBA) {
      self.init(srgbRed: rgba.red, green: rgba.green, blue: rgba.blue, alpha: rgba.alpha)
    }
  }
#endif
