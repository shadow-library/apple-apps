import Foundation

/// The owner's ten colors as they are written to HTML, and the way back from the colors of other programs.
enum HTMLColor {
  struct Shades {
    let text: String
    let mark: String
    let darkText: String
    let darkMark: String
  }

  static func shades(of color: FolioColor) -> Shades {
    switch color {
    case .gray: Shades(text: "#6e6e73", mark: "#e9e9eb", darkText: "#a1a1a6", darkMark: "#3a3a3c")
    case .brown: Shades(text: "#84583a", mark: "#f0e2d8", darkText: "#c9a183", darkMark: "#4a3426")
    case .orange: Shades(text: "#b3500b", mark: "#ffe3cc", darkText: "#f5a160", darkMark: "#5a3111")
    case .yellow: Shades(text: "#806000", mark: "#fff0b3", darkText: "#e8c350", darkMark: "#4d3e08")
    case .green: Shades(text: "#2b7a3d", mark: "#d9f2dd", darkText: "#7ccf8d", darkMark: "#1f4428")
    case .teal: Shades(text: "#0f7480", mark: "#d0f0f2", darkText: "#6cc8d1", darkMark: "#12424a")
    case .blue: Shades(text: "#1f62c4", mark: "#d9e8ff", darkText: "#86b4f7", darkMark: "#1d3a68")
    case .purple: Shades(text: "#7341bd", mark: "#eadfff", darkText: "#bb9af0", darkMark: "#432c69")
    case .pink: Shades(text: "#b52b75", mark: "#ffdcec", darkText: "#f091bd", darkMark: "#5e2140")
    case .red: Shades(text: "#c22f2a", mark: "#ffdedb", darkText: "#f58f89", darkMark: "#61221f")
    }
  }

  /// The color a class names: ours, or one of a Notion export, whose teal is the owner's green.
  static func named(_ name: Substring) -> FolioColor? {
    switch name {
    case "teal": .green
    case "default", "": nil
    default: FolioColor(rawValue: String(name))
    }
  }

  /// The owner's color nearest to a CSS color, only when it plainly is one: black, white, greys, near-greys and what lies between two hues mean no color, since most
  /// pages set them for their looks.
  static func nearest(to css: String) -> FolioColor? {
    let value = css.trimmingCharacters(in: .whitespaces).lowercased()
    if let own = own[value] { return own }
    guard let (red, green, blue) = components(value) else { return nil }
    let high = max(red, green, blue)
    let low = min(red, green, blue)
    let chroma = high - low
    let lightness = (high + low) / 2
    guard chroma >= 0.1, lightness > 0.1 else { return nil }
    let saturation = chroma / (1 - abs(2 * lightness - 1))
    guard saturation >= 0.3 else { return nil }
    let sector = high == red ? (green - blue) / chroma : high == green ? (blue - red) / chroma + 2 : (red - green) / chroma + 4
    let hue = (sector * 60 + 360).truncatingRemainder(dividingBy: 360)
    switch hue {
    case ..<11, 349...: return .red
    case 16..<43: return lightness < 0.4 && saturation < 0.7 ? .brown : .orange
    case 46..<66: return .yellow
    case 80..<158: return .green
    case 168..<192: return .teal
    case 200..<248: return .blue
    case 256..<292: return .purple
    case 304..<341: return .pink
    default: return nil
    }
  }

  private static let own: [String: FolioColor] = Dictionary(
    FolioColor.allCases.flatMap { color in
      let shades = shades(of: color)
      return [shades.text, shades.mark, shades.darkText, shades.darkMark].flatMap { hex -> [(String, FolioColor)] in
        guard let (red, green, blue) = components(hex) else { return [(hex, color)] }
        let numbers = [red, green, blue].map { String(Int(($0 * 255).rounded())) }
        return [(hex, color), ("rgb(" + numbers.joined(separator: ", ") + ")", color)]
      }
    }, uniquingKeysWith: { first, _ in first })

  private static let names: [String: String] = [
    "red": "#ff0000", "darkred": "#8b0000", "crimson": "#dc143c", "green": "#008000", "lime": "#00ff00", "darkgreen": "#006400", "blue": "#0000ff", "navy": "#000080",
    "darkblue": "#00008b", "royalblue": "#4169e1", "yellow": "#ffff00", "gold": "#ffd700", "orange": "#ffa500", "purple": "#800080", "violet": "#ee82ee", "indigo": "#4b0082",
    "pink": "#ffc0cb", "hotpink": "#ff69b4", "magenta": "#ff00ff", "fuchsia": "#ff00ff", "teal": "#008080", "cyan": "#00ffff", "aqua": "#00ffff", "brown": "#a52a2a",
    "saddlebrown": "#8b4513", "sienna": "#a0522d",
  ]

  /// Red, green and blue from 0 to 1; nil for what is no plain or for a transparent color.
  private static func components(_ value: String) -> (Double, Double, Double)? {
    if value == "brown" { return (0.52, 0.35, 0.2) }
    let value = names[value] ?? value
    if value.hasPrefix("#") {
      let digits = value.dropFirst().compactMap(\.hexDigitValue)
      guard digits.count == value.utf8.count - 1 else { return nil }
      switch digits.count {
      case 3, 4:
        if digits.count == 4, digits[3] < 4 { return nil }
        return (Double(digits[0]) / 15, Double(digits[1]) / 15, Double(digits[2]) / 15)
      case 6, 8:
        if digits.count == 8, digits[6] < 4 { return nil }
        return (Double(digits[0] * 16 + digits[1]) / 255, Double(digits[2] * 16 + digits[3]) / 255, Double(digits[4] * 16 + digits[5]) / 255)
      default: return nil
      }
    }
    guard value.hasPrefix("rgb"), let open = value.firstIndex(of: "("), let close = value.lastIndex(of: ")"), open < close else { return nil }
    let parts = value[value.index(after: open)..<close].split(whereSeparator: { ", /".contains($0) }).map(String.init)
    guard parts.count == 3 || parts.count == 4 else { return nil }
    let numbers = parts.enumerated().compactMap { index, part -> Double? in
      if part.hasSuffix("%") { return Double(part.dropLast()).map { $0 / 100 } }
      return Double(part).map { index == 3 ? $0 : $0 / 255 }
    }
    guard numbers.count == parts.count, numbers.allSatisfy({ (0...1).contains($0) }), numbers.count == 3 || numbers[3] >= 0.25 else { return nil }
    return (numbers[0], numbers[1], numbers[2])
  }
}
