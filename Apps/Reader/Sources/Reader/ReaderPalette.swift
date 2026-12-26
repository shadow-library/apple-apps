import ShadowDesignSystem
import SwiftUI

nonisolated struct ReaderPalette: Hashable, Sendable {
  let surface: ShadowRGBA
  let text: ShadowRGBA
  let secondaryText: ShadowRGBA
  let tertiaryText: ShadowRGBA
  let rule: ShadowRGBA
  let link: ShadowRGBA
  let well: ShadowRGBA
  let isDark: Bool

  static func resolve(_ theme: ReaderTheme, scheme: ColorScheme, increasedContrast: Bool = false) -> ReaderPalette {
    switch theme {
    case .system: semantic(scheme, increasedContrast: increasedContrast)
    case .light: semantic(.light, increasedContrast: increasedContrast)
    case .dark: semantic(.dark, increasedContrast: increasedContrast)
    case .paper:
      paper(increasedContrast: increasedContrast)
    case .black:
      black(increasedContrast: increasedContrast)
    }
  }

  private static func paper(increasedContrast: Bool) -> ReaderPalette {
    func value(_ token: ShadowColorToken) -> ShadowRGBA { token.rgba(for: .light, increasedContrast: increasedContrast) }
    return ReaderPalette(
      surface: value(.readerPaperSurface), text: value(.readerPaperTextPrimary), secondaryText: value(.readerPaperTextSecondary),
      tertiaryText: value(.readerPaperTextTertiary), rule: value(.readerPaperRule), link: value(.accentText),
      well: value(.readerPaperRule), isDark: false)
  }

  private static func black(increasedContrast: Bool) -> ReaderPalette {
    func value(_ token: ShadowColorToken) -> ShadowRGBA { token.rgba(for: .dark, increasedContrast: increasedContrast) }
    return ReaderPalette(
      surface: value(.readerBlackSurface), text: value(.readerBlackTextPrimary), secondaryText: value(.readerBlackTextSecondary),
      tertiaryText: value(.readerBlackTextTertiary), rule: value(.readerBlackRule), link: value(.accentText),
      well: value(.readerBlackRule), isDark: true)
  }

  private static func semantic(_ scheme: ColorScheme, increasedContrast: Bool) -> ReaderPalette {
    func value(_ token: ShadowColorToken) -> ShadowRGBA { token.rgba(for: scheme, increasedContrast: increasedContrast) }
    return ReaderPalette(
      surface: value(.surfaceCard), text: value(.textPrimary), secondaryText: value(.textSecondary), tertiaryText: value(.textTertiary), rule: value(.borderSubtle),
      link: value(.accentText), well: value(.surfaceWell), isDark: scheme == .dark)
  }

  static let dimming = ShadowColorToken.readerBlackSurface.rgba(for: .dark)

  /// The mark on a searched word, clear on the page and on the panels, which `accentSoft` is not.
  var highlight: ShadowRGBA { ShadowRGBA(red: link.red, green: link.green, blue: link.blue, alpha: 0.25) }

  var colorScheme: ColorScheme { isDark ? .dark : .light }
}

extension ShadowRGBA {
  nonisolated var color: Color {
    Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
  }
}
