import FolioCore
import Foundation
import ShadowDesignSystem
import SwiftUI
import Testing

@testable import Folio

@MainActor
@Suite("FolioPalette", TestTimeLimit.quick)
struct FolioPaletteTests {
  @Test("should give each color a token of its own")
  func shouldGiveDistinctTokens() {
    #expect(Set(FolioColor.allCases.map { FolioPalette.token($0) }).count == FolioColor.allCases.count)
  }

  @Test("should keep colored words readable on the page and on a ground of the same color", arguments: FolioColor.allCases, [ColorScheme.light, .dark])
  func shouldKeepWordsReadable(color: FolioColor, scheme: ColorScheme) {
    let page = ShadowColorToken.surfaceApp.rgba(for: scheme)
    let hue = FolioPalette.token(color).rgba(for: scheme)
    func laid(_ part: KeyPath<ShadowRGBA, Double>) -> Double { page[keyPath: part] * (1 - FolioPalette.tintOpacity) + hue[keyPath: part] * FolioPalette.tintOpacity }
    let ground = ShadowRGBA(red: laid(\.red), green: laid(\.green), blue: laid(\.blue))
    let ink = FolioPalette.ink(color).rgba(for: scheme)
    #expect(Self.contrast(ink, page) >= 4.5)
    #expect(Self.contrast(ink, ground) >= 4.5)
  }

  private static func contrast(_ first: ShadowRGBA, _ second: ShadowRGBA) -> Double {
    let (light, dark) = (max(luminance(first), luminance(second)), min(luminance(first), luminance(second)))
    return (light + 0.05) / (dark + 0.05)
  }

  private static func luminance(_ color: ShadowRGBA) -> Double {
    func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
    return 0.2126 * linear(color.red) + 0.7152 * linear(color.green) + 0.0722 * linear(color.blue)
  }
}
