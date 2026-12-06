import Foundation

nonisolated enum ReaderTheme: String, Codable, CaseIterable, Identifiable, Sendable {
  case system
  case light
  case dark
  case paper
  case black

  var id: Self { self }
}

nonisolated enum ReaderTypeface: String, Codable, CaseIterable, Identifiable, Sendable {
  case serif
  case sans
  case rounded
  case mono

  var id: Self { self }
}

nonisolated enum ReadingMode: String, Codable, CaseIterable, Identifiable, Sendable {
  case scroll
  case paged
  case chapter

  var id: Self { self }
}

nonisolated enum ReaderAlignment: String, Codable, CaseIterable, Identifiable, Sendable {
  case natural
  case justified

  var id: Self { self }
}

nonisolated enum TapZoneLayout: String, Codable, CaseIterable, Identifiable, Sendable {
  case standard
  case swapped
  case off

  var id: Self { self }
}

nonisolated enum AppearancePreset: String, CaseIterable, Identifiable, Sendable {
  case compact
  case comfortable
  case largePrint

  var id: Self { self }
}

/// Decoding keeps every member it understands, so a value written by a newer build loses only what this build does not know.
nonisolated struct ReadingAppearance: Codable, Hashable, Sendable {
  static let sizeSteps = -6...23
  static let pointSizes = 12.0...64.0
  static let lineHeights = 1.3...2.2
  static let paragraphSpacings = 0.0...1.5
  static let margins = 8.0...48.0
  static let dimmings = 0.0...0.6

  static let standard = ReadingAppearance()

  var theme: ReaderTheme
  var typeface: ReaderTypeface
  var sizeStep: Int
  var lineHeight: Double
  var paragraphSpacing: Double
  var margin: Double
  var alignment: ReaderAlignment
  var hyphenation: Bool
  var indentsParagraphs: Bool
  var mode: ReadingMode
  var tapZones: TapZoneLayout
  var dimming: Double

  init(
    theme: ReaderTheme = .system, typeface: ReaderTypeface = .serif, sizeStep: Int = 0, lineHeight: Double = 1.5, paragraphSpacing: Double = 0.6, margin: Double = 20,
    alignment: ReaderAlignment = .natural, hyphenation: Bool = true, indentsParagraphs: Bool = false, mode: ReadingMode = .scroll, tapZones: TapZoneLayout = .standard,
    dimming: Double = 0
  ) {
    self.theme = theme
    self.typeface = typeface
    self.sizeStep = sizeStep
    self.lineHeight = lineHeight
    self.paragraphSpacing = paragraphSpacing
    self.margin = margin
    self.alignment = alignment
    self.hyphenation = hyphenation
    self.indentsParagraphs = indentsParagraphs
    self.mode = mode
    self.tapZones = tapZones
    self.dimming = dimming
    self = clamped()
  }

  private enum CodingKeys: String, CodingKey {
    case theme, typeface, sizeStep, lineHeight, paragraphSpacing, margin, alignment, hyphenation, indentsParagraphs, mode, tapZones, dimming
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let standard = Self.standard
    func value<Value: Decodable>(_ key: CodingKeys, _ fallback: Value) -> Value { (try? container.decodeIfPresent(Value.self, forKey: key)) ?? fallback }
    self.init(
      theme: value(.theme, standard.theme), typeface: value(.typeface, standard.typeface), sizeStep: value(.sizeStep, standard.sizeStep),
      lineHeight: value(.lineHeight, standard.lineHeight), paragraphSpacing: value(.paragraphSpacing, standard.paragraphSpacing), margin: value(.margin, standard.margin),
      alignment: value(.alignment, standard.alignment), hyphenation: value(.hyphenation, standard.hyphenation),
      indentsParagraphs: value(.indentsParagraphs, standard.indentsParagraphs), mode: value(.mode, standard.mode), tapZones: value(.tapZones, standard.tapZones),
      dimming: value(.dimming, standard.dimming))
  }

  func clamped() -> ReadingAppearance {
    var copy = self
    copy.sizeStep = min(max(sizeStep, Self.sizeSteps.lowerBound), Self.sizeSteps.upperBound)
    copy.lineHeight = Self.clamp(lineHeight, to: Self.lineHeights)
    copy.paragraphSpacing = Self.clamp(paragraphSpacing, to: Self.paragraphSpacings)
    copy.margin = Self.clamp(margin, to: Self.margins)
    copy.dimming = Self.clamp(dimming, to: Self.dimmings)
    return copy
  }

  func pointSize(base: Double) -> Double {
    Self.clamp(base + Double(sizeStep), to: Self.pointSizes)
  }

  var layoutFingerprint: String {
    [
      typeface.rawValue, String(sizeStep), Self.format(lineHeight), Self.format(paragraphSpacing), alignment.rawValue, hyphenation ? "h" : "-",
      indentsParagraphs ? "i" : "-",
    ]
    .joined(separator: "|")
  }

  func applying(_ preset: AppearancePreset) -> ReadingAppearance {
    var copy = self
    switch preset {
    case .compact:
      copy.sizeStep = -2
      copy.lineHeight = 1.35
      copy.paragraphSpacing = 0.4
      copy.margin = 12
    case .comfortable:
      copy.sizeStep = 0
      copy.lineHeight = 1.5
      copy.paragraphSpacing = 0.6
      copy.margin = 20
    case .largePrint:
      copy.sizeStep = 8
      copy.lineHeight = 1.7
      copy.paragraphSpacing = 0.8
      copy.margin = 24
    }
    return copy.clamped()
  }

  func matches(_ preset: AppearancePreset) -> Bool {
    applying(preset) == self
  }

  private static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
    guard value.isFinite else { return range.lowerBound }
    return min(max(value, range.lowerBound), range.upperBound)
  }

  private static func format(_ value: Double) -> String {
    String(Int((value * 100).rounded()))
  }
}
