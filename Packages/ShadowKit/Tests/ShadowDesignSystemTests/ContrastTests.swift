import Foundation
import SwiftUI
import Testing

@testable import ShadowDesignSystem

struct ContrastCase: Sendable, CustomTestStringConvertible {
  let foreground: ShadowColorToken
  let background: ShadowColorToken
  let colorScheme: ColorScheme
  var isIncreased = false

  var testDescription: String { "\(foreground.rawValue) on \(background.rawValue) (\(colorScheme)\(isIncreased ? ", increased contrast" : ""))" }

  var ratio: Double {
    // Translucent fills such as dark *-bg-subtle are composited over surface-card, where they sit.
    let base = ShadowColorToken.surfaceCard.rgba(for: colorScheme, increasedContrast: isIncreased)
    let surface = background.rgba(for: colorScheme, increasedContrast: isIncreased).composited(over: base)
    return foreground.rgba(for: colorScheme, increasedContrast: isIncreased).composited(over: surface).contrastRatio(against: surface)
  }

  static func pairs(
    _ foregrounds: [ShadowColorToken], on backgrounds: [ShadowColorToken], in schemes: [ColorScheme] = ColorScheme.allCases, increased: Bool = false
  ) -> [Self] {
    foregrounds.flatMap { foreground in
      backgrounds.flatMap { background in schemes.map { Self(foreground: foreground, background: background, colorScheme: $0, isIncreased: increased) } }
    }
  }

  static let textTokens: [ShadowColorToken] = [.textPrimary, .textSecondary, .textTertiary, .textPlaceholder]
  static let textSurfaces: [ShadowColorToken] = [.surfaceApp, .surfaceCard, .surfaceRaised, .surfaceWell]

  static let documented: [Self] =
    pairs([.textPrimary, .textSecondary, .accentText], on: [.surfaceCard, .surfaceApp])
    + pairs([.textPrimary, .textSecondary], on: [.surfaceRaised])
    + pairs([.destructiveLabel], on: [.surfaceCard])
    + pairs(textTokens, on: textSurfaces)
    + pairs([.textOnTooltip], on: [.surfaceTooltip])
    + pairs([.accentText], on: [.accentSoft])
    + pairs([.neutralText, .infoText], on: [.surfaceCard, .surfaceApp])
    + pairs([.successText], on: [.surfaceCard, .surfaceApp])
    + pairs([.dangerText], on: [.surfaceCard, .surfaceApp])
    + pairs([.neutralTextOnSubtle], on: [.neutralBgSubtle])
    + pairs([.successTextOnSubtle], on: [.successBgSubtle])
    + pairs([.warningTextOnSubtle], on: [.warningBgSubtle])
    + pairs([.dangerTextOnSubtle], on: [.dangerBgSubtle])
    + pairs([.infoTextOnSubtle], on: [.infoBgSubtle])
    + pairs([.onAccent], on: [.accent, .accentHover, .accentActive, .selectionRow])
    + pairs([.dangerOnSolid], on: [.dangerSolid, .dangerSolidHover, .dangerSolidActive])
    + pairs([.warningOnSolid], on: [.warningSolidStrong])
    + pairs([.neutralOnSolid], on: [.neutralSolid])
    + pairs([.textPrimary], on: [.bgHover, .bgPressed, .surfaceWell])
    + pairs([.accentText], on: [.surfaceCard, .surfaceRaised])
    + pairs([.readerPaperTextPrimary, .readerPaperTextSecondary, .readerPaperTextTertiary], on: [.readerPaperSurface])
    + pairs([.readerBlackTextPrimary, .readerBlackTextSecondary, .readerBlackTextTertiary], on: [.readerBlackSurface])
    + CoverPalette.all.flatMap { pairs([$0.ink], on: [$0.ground]) + pairs([$0.onTint], on: [$0.tint]) }

  static let coverOrnaments: [Self] = CoverPalette.all.flatMap { pairs([$0.accent], on: [$0.ground]) }
}

@Suite("Text contrast")
struct ContrastTests {
  @Test("should reach 4.5:1 for every documented text pair", arguments: ContrastCase.documented)
  func reachesTextContrast(pair: ContrastCase) {
    #expect(pair.ratio >= 4.5, "\(pair.testDescription) is \(pair.ratio):1")
  }

  @Test(
    "should reach 7:1 for every text token on every text surface with Increase Contrast",
    arguments: ContrastCase.pairs([.textPrimary, .textSecondary, .textTertiary], on: ContrastCase.textSurfaces, increased: true))
  func reachesIncreasedTextContrast(pair: ContrastCase) {
    #expect(pair.ratio >= 7, "\(pair.testDescription) is \(pair.ratio):1")
  }

  @Test("should give Increase Contrast a darker or lighter variant of each secondary text token and keep primary text", arguments: ColorScheme.allCases)
  func increasedVariantsDiffer(scheme: ColorScheme) {
    for token in [ShadowColorToken.textSecondary, .textTertiary, .textPlaceholder] {
      #expect(token.rgba(for: scheme, increasedContrast: true) != token.rgba(for: scheme), "\(token.rawValue) in \(scheme)")
    }
    #expect(ShadowColorToken.textPrimary.rgba(for: scheme, increasedContrast: true) == ShadowColorToken.textPrimary.rgba(for: scheme))
  }

  @Test(
    "should reach 4.5:1 for placeholders on every text surface with Increase Contrast",
    arguments: ContrastCase.pairs([.textPlaceholder], on: ContrastCase.textSurfaces, increased: true))
  func reachesIncreasedPlaceholderContrast(pair: ContrastCase) {
    #expect(pair.ratio >= 4.5, "\(pair.testDescription) is \(pair.ratio):1")
  }

  @Test("should keep placeholders lighter than entered text and secondary text, also with Increase Contrast", arguments: ColorScheme.allCases, [false, true])
  func placeholderIsNotPrimary(scheme: ColorScheme, increased: Bool) {
    let surface = ShadowColorToken.surfaceCard.rgba(for: scheme, increasedContrast: increased)
    func ratio(_ token: ShadowColorToken) -> Double { token.rgba(for: scheme, increasedContrast: increased).contrastRatio(against: surface) }
    #expect(ratio(.textPlaceholder) < ratio(.textPrimary))
    if increased { #expect(ratio(.textPlaceholder) < ratio(.textSecondary)) }
  }

  @Test("should reach 4.5:1 for white text on every swipe tile", arguments: ShadowRowActionKind.allCases, ColorScheme.allCases)
  func swipeTileContrast(kind: ShadowRowActionKind, scheme: ColorScheme) {
    let pair = ContrastCase(foreground: .onAccent, background: kind.token, colorScheme: scheme)
    #expect(pair.ratio >= 4.5, "\(pair.testDescription) is \(pair.ratio):1")
  }

  @Test(
    "should reach 3:1 for control outlines on every surface they sit on",
    arguments: ContrastCase.pairs([.borderControl], on: [.surfaceCard, .surfaceApp, .surfaceRaised, .surfaceWell]))
  func reachesControlOutlineContrast(pair: ContrastCase) {
    #expect(pair.ratio >= 3, "\(pair.testDescription) is \(pair.ratio):1")
  }

  @Test("should reach 3:1 for every cover ornament on its ground", arguments: ContrastCase.coverOrnaments)
  func reachesCoverOrnamentContrast(pair: ContrastCase) {
    #expect(pair.ratio >= 3, "\(pair.testDescription) is \(pair.ratio):1")
  }

  @Test("should keep reader Paper and Black the same in light and dark")
  func readerThemesIgnoreAppearance() {
    let tokens: [ShadowColorToken] = [
      .readerPaperSurface, .readerPaperTextPrimary, .readerPaperTextSecondary, .readerPaperTextTertiary, .readerPaperRule,
      .readerBlackSurface, .readerBlackTextPrimary, .readerBlackTextSecondary, .readerBlackTextTertiary, .readerBlackRule,
    ]
    for token in tokens { #expect(token.light == token.dark, "\(token.rawValue)") }
    #expect(ShadowColorToken.readerBlackSurface.light == ShadowRGBA(red: 0, green: 0, blue: 0))
  }

  @Test("should tint a touch window with an accent that reads on every dark sheet surface, the system's own greys included")
  func touchTintReadsAsText() {
    let tint = ShadowTheme.tint(for: .touch).rgba(for: .dark)
    let systemSheet = ShadowRGBA(hex: 0x1C1C1E)
    let systemRow = ShadowRGBA(hex: 0x2C2C2E)
    let surfaces = [ShadowColorToken.surfaceApp, .surfaceCard, .surfaceRaised].map { $0.rgba(for: .dark) } + [systemSheet, systemRow]
    for surface in surfaces { #expect(tint.contrastRatio(against: surface) >= 4.5) }
  }

  @Test("should keep hints and placeholders readable in a field on a dark sheet, the system's own greys included", arguments: [ShadowColorToken.textTertiary, .textPlaceholder])
  func fieldHintsReadInSheets(token: ShadowColorToken) {
    let hint = token.rgba(for: .dark)
    let well = ShadowColorToken.surfaceWell.rgba(for: .dark)
    let sheets = [ShadowColorToken.surfaceRaised.rgba(for: .dark), ShadowRGBA(hex: 0x1C1C1E)].map { well.composited(over: $0) } + [ShadowRGBA(hex: 0x2C2C2E)]
    for sheet in sheets { #expect(hint.contrastRatio(against: sheet) >= 4.5) }
  }

  @Test("should give a selected sidebar row's white label an accent that reads, which the touch tint does not", arguments: ColorScheme.allCases)
  func sidebarSelectionReads(scheme: ColorScheme) {
    #expect(ShadowColorToken.onAccent.rgba(for: scheme).contrastRatio(against: ShadowColorToken.accent.rgba(for: scheme)) >= 4.5)
    #expect(ShadowColorToken.onAccent.rgba(for: .dark).contrastRatio(against: ShadowTheme.tint(for: .touch).rgba(for: .dark)) < 4.5)
  }

  @Test("should keep white labels on the accent and danger fills of prominent buttons", arguments: ColorScheme.allCases, [false, true])
  func prominentLabelsRead(scheme: ColorScheme, isDestructive: Bool) {
    let pair = ContrastCase(foreground: ShadowProminentButton.label(isEnabled: true), background: ShadowProminentButton.fill(isDestructive: isDestructive), colorScheme: scheme)
    #expect(ShadowProminentButton.label(isEnabled: true) == .onAccent)
    #expect(pair.ratio >= 4.5, "\(pair.testDescription) is \(pair.ratio):1")
  }

  @Test("should draw a disabled prominent label that reads on the pale fill the system gives it", arguments: ColorScheme.allCases)
  func disabledProminentLabelReads(scheme: ColorScheme) {
    let label = ShadowProminentButton.label(isEnabled: false)
    for surface in [ShadowColorToken.surfaceCard, .surfaceRaised, .surfaceWell] {
      let pair = ContrastCase(foreground: label, background: surface, colorScheme: scheme)
      #expect(pair.ratio >= 4.5, "\(pair.testDescription) is \(pair.ratio):1")
    }
  }

  @Test("should compute WCAG contrast at its extremes")
  func computesReferenceRatios() {
    let black = ShadowRGBA(red: 0, green: 0, blue: 0)
    let white = ShadowRGBA(red: 1, green: 1, blue: 1)
    #expect(abs(black.contrastRatio(against: white) - 21) < 0.001)
    #expect(white.contrastRatio(against: white) == 1)
  }
}

extension ShadowRGBA {
  func composited(over background: ShadowRGBA) -> ShadowRGBA {
    func blend(_ top: Double, _ bottom: Double) -> Double { top * alpha + bottom * (1 - alpha) }
    return ShadowRGBA(red: blend(red, background.red), green: blend(green, background.green), blue: blend(blue, background.blue))
  }

  var relativeLuminance: Double {
    func linear(_ channel: Double) -> Double {
      channel <= 0.040_45 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
  }

  func contrastRatio(against background: ShadowRGBA) -> Double {
    let luminances = [relativeLuminance, background.relativeLuminance].sorted(by: >)
    return (luminances[0] + 0.05) / (luminances[1] + 0.05)
  }
}
