import SwiftUI

nonisolated public struct CoverPalette: Sendable, Equatable {
  public let ground: ShadowColorToken
  public let ink: ShadowColorToken
  public let accent: ShadowColorToken
  public let tint: ShadowColorToken
  public let onTint: ShadowColorToken

  public static let all: [CoverPalette] = [
    CoverPalette(ground: .coverSlateGround, ink: .coverSlateInk, accent: .coverSlateAccent, tint: .coverSlateTint, onTint: .coverSlateOnTint),
    CoverPalette(ground: .coverTealGround, ink: .coverTealInk, accent: .coverTealAccent, tint: .coverTealTint, onTint: .coverTealOnTint),
    CoverPalette(ground: .coverPlumGround, ink: .coverPlumInk, accent: .coverPlumAccent, tint: .coverPlumTint, onTint: .coverPlumOnTint),
    CoverPalette(ground: .coverOchreGround, ink: .coverOchreInk, accent: .coverOchreAccent, tint: .coverOchreTint, onTint: .coverOchreOnTint),
    CoverPalette(ground: .coverRoseGround, ink: .coverRoseInk, accent: .coverRoseAccent, tint: .coverRoseTint, onTint: .coverRoseOnTint),
    CoverPalette(ground: .coverIndigoGround, ink: .coverIndigoInk, accent: .coverIndigoAccent, tint: .coverIndigoTint, onTint: .coverIndigoOnTint),
  ]

  public static func pair(at index: Int) -> CoverPalette {
    let count = all.count
    return all[((index % count) + count) % count]
  }
}
