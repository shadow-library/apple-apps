import CoreText
import Foundation
import ReaderCore
import Testing

@testable import Reader

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

@MainActor
@Suite("ReadingAppearance", TestTimeLimit.quick)
struct ReaderAppearanceTests {
  @Test("should clamp every value into its range")
  func shouldClamp() {
    let appearance = ReadingAppearance(sizeStep: 99, lineHeight: 9, paragraphSpacing: -1, margin: .infinity, dimming: 2)

    #expect(appearance.sizeStep == ReadingAppearance.sizeSteps.upperBound)
    #expect(appearance.lineHeight == ReadingAppearance.lineHeights.upperBound)
    #expect(appearance.paragraphSpacing == ReadingAppearance.paragraphSpacings.lowerBound)
    #expect(appearance.margin == ReadingAppearance.margins.lowerBound)
    #expect(appearance.dimming == ReadingAppearance.dimmings.upperBound)
  }

  @Test("should keep the members it knows when decoding a value with unknown or broken members")
  func shouldDecodeTolerantly() throws {
    let json = Data(#"{"theme":"sepia","typeface":"sans","sizeStep":3,"mode":"paged","future":true,"margin":"wide"}"#.utf8)

    let appearance = try JSONDecoder().decode(ReadingAppearance.self, from: json)

    #expect(appearance.theme == ReadingAppearance.standard.theme)
    #expect(appearance.typeface == .sans)
    #expect(appearance.sizeStep == 3)
    #expect(appearance.mode == .paged)
    #expect(appearance.margin == ReadingAppearance.standard.margin)
  }

  @Test("should slant every typeface's italics", arguments: ReaderTypeface.allCases)
  func shouldSlantItalics(typeface: ReaderTypeface) {
    let upright = ReaderFonts.font(typeface, size: 40)
    let italic = ReaderFonts.font(typeface, size: 40, italic: true)

    let height = { (font: PlatformFont) in NSAttributedString(string: "Harbor", attributes: [.font: font]).size().height }
    #expect(abs(height(italic) - height(upright)) < 4)
    #expect(CTFontGetSlantAngle(italic) != CTFontGetSlantAngle(upright) || CTFontGetMatrix(italic).c > 0)
  }

  @Test("should keep the layout fingerprint when only the theme, mode, tap zones or dimming change")
  func shouldIgnoreNonLayoutChangesInFingerprint() {
    let base = ReadingAppearance()
    let restyled = ReadingAppearance(theme: .black, mode: .paged, tapZones: .off, dimming: 0.3)
    let resized = ReadingAppearance(sizeStep: 2)

    #expect(base.layoutFingerprint == restyled.layoutFingerprint)
    #expect(base.layoutFingerprint != resized.layoutFingerprint)
  }

  @Test("should match a preset only after applying it")
  func shouldMatchPresets() {
    let large = ReadingAppearance().applying(.largePrint)

    #expect(large.matches(.largePrint))
    #expect(!large.matches(.compact))
    #expect(ReadingAppearance().matches(.comfortable))
  }

  @Test("should save for every novel by default and for one novel only when asked")
  func shouldSaveByScope() throws {
    let suite = "com.shadow.apps.reader.tests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let preferences = ReaderPreferences(defaults: defaults)
    let first = try LibraryHarness.novel("first")
    let second = try LibraryHarness.novel("second")

    preferences.save(ReadingAppearance(theme: .paper), for: first, scope: .everyNovel)
    preferences.save(ReadingAppearance(theme: .black), for: second, scope: .thisNovel)

    #expect(preferences.appearance(for: first).theme == .paper)
    #expect(preferences.appearance(for: second).theme == .black)
    #expect(preferences.scope(for: first) == .everyNovel)
    #expect(preferences.scope(for: second) == .thisNovel)

    preferences.save(ReadingAppearance(theme: .dark), for: second, scope: .everyNovel)

    #expect(preferences.scope(for: second) == .everyNovel)
    #expect(preferences.appearance(for: first).theme == .dark)
  }

  @Test("should ask about other devices until turned off")
  func shouldAskAboutOtherDevicesByDefault() throws {
    let suite = "com.shadow.apps.reader.tests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let preferences = ReaderPreferences(defaults: defaults)

    #expect(preferences.asksAboutOtherDevices)
    preferences.asksAboutOtherDevices = false
    #expect(!preferences.asksAboutOtherDevices)
  }
}
