import CoreGraphics
import Testing

@testable import ShadowDesignSystem

@Suite("Welcome layout")
struct ShadowWelcomeLayoutTests {
  @Test("should let the actions scroll with the page at accessibility sizes")
  func accessibility() {
    #expect(!ShadowWelcomeLayout.pinsActions(isAccessibilitySize: true, footerHeight: 200, pageHeight: 800))
  }

  @Test("should pin the actions until they take more than half of the page")
  func share() {
    #expect(ShadowWelcomeLayout.pinsActions(isAccessibilitySize: false, footerHeight: 290, pageHeight: 647))
    #expect(!ShadowWelcomeLayout.pinsActions(isAccessibilitySize: false, footerHeight: 340, pageHeight: 647))
  }

  @Test("should pin the actions and use the full layout before the page is measured")
  func unmeasured() {
    #expect(ShadowWelcomeLayout.pinsActions(isAccessibilitySize: false, footerHeight: 0, pageHeight: 0))
    #expect(!ShadowWelcomeLayout.isShort(pageHeight: 0))
  }

  @Test("should tighten the page on an iPhone SE and not on an iPhone 17")
  func short() {
    #expect(ShadowWelcomeLayout.isShort(pageHeight: 647))
    #expect(!ShadowWelcomeLayout.isShort(pageHeight: 759))
  }
}
