import ShadowDesignSystem
import SwiftUI

/// The color of words. A palette color is made for shapes and is too faint for text, so words take it mixed with the text color.
nonisolated struct FolioInk: Hashable, Sendable {
  let token: ShadowColorToken
  private let share: Double

  static func plain(_ token: ShadowColorToken) -> FolioInk { FolioInk(token: token, share: 0) }
  static func tinted(_ token: ShadowColorToken) -> FolioInk { FolioInk(token: token, share: 0.35) }

  func rgba(for scheme: ColorScheme, increasedContrast: Bool = false) -> ShadowRGBA {
    let hue = token.rgba(for: scheme, increasedContrast: increasedContrast)
    guard share > 0 else { return hue }
    let text = ShadowColorToken.textPrimary.rgba(for: scheme, increasedContrast: increasedContrast)
    func mixed(_ part: KeyPath<ShadowRGBA, Double>) -> Double { hue[keyPath: part] * (1 - share) + text[keyPath: part] * share }
    return ShadowRGBA(red: mixed(\.red), green: mixed(\.green), blue: mixed(\.blue), alpha: hue.alpha)
  }

  var color: Color { share > 0 ? token.color.mix(with: ShadowColor.textPrimary, by: share, in: .device) : token.color }
}
