import FolioCore
import ShadowDesignSystem
import SwiftUI

/// The one place that says which design token stands for each color the owner can choose.
nonisolated enum FolioPalette {
  /// How much of a hue lies under words; text keeps its own color on it, so every pair stays readable in both schemes.
  static let tintOpacity = 0.16

  static func token(_ color: FolioColor?) -> ShadowColorToken {
    switch color {
    case .gray, nil: .chartNeutral
    case .brown: .coverOchreAccent
    case .orange: .chart2
    case .yellow: .chart4
    case .green: .chart6
    case .teal: .chart3
    case .blue: .chart1
    case .purple: .chart7
    case .pink: .chart5
    case .red: .chart8
    }
  }

  static func ink(_ color: FolioColor) -> FolioInk { .tinted(token(color)) }
  static func hue(_ color: FolioColor?) -> Color { token(color).color }
  /// The ground of a row's bar in a calendar or a timeline.
  static func bar(_ color: FolioColor?) -> Color { color.map(tint) ?? ShadowColor.accent.opacity(tintOpacity) }
  static func tint(_ color: FolioColor?) -> Color { token(color).color.opacity(tintOpacity) }

  static func name(_ color: FolioColor) -> LocalizedStringResource {
    switch color {
    case .gray: LocalizedStringResource("Gray", table: "Shared")
    case .brown: LocalizedStringResource("Brown", table: "Shared")
    case .orange: LocalizedStringResource("Orange", table: "Shared")
    case .yellow: LocalizedStringResource("Yellow", table: "Shared")
    case .green: LocalizedStringResource("Green", table: "Shared")
    case .teal: LocalizedStringResource("Teal", table: "Shared")
    case .blue: LocalizedStringResource("Blue", table: "Shared")
    case .purple: LocalizedStringResource("Purple", table: "Shared")
    case .pink: LocalizedStringResource("Pink", table: "Shared")
    case .red: LocalizedStringResource("Red", table: "Shared")
    }
  }

  /// A cover without a picture.
  static func cover(_ color: FolioColor) -> CoverPalette {
    let index =
      switch color {
      case .gray, .blue: 0
      case .green, .teal: 1
      case .purple, .pink: 2
      case .brown, .orange, .yellow: 3
      case .red: 4
      }
    return CoverPalette.pair(at: index)
  }
}

/// A cover without a picture. The grounds of `CoverPalette` are light in both appearances, so a dark page takes the deep tone of the same pair.
struct CoverGround: View {
  let color: FolioColor
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    let palette = FolioPalette.cover(color)
    (colorScheme == .dark ? palette.tint : palette.ground).color
  }
}
