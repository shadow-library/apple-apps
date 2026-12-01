import SwiftUI
import Testing

@testable import ShadowDesignSystem

@Suite("ShadowLoading")
struct ShadowLoadingTests {
  @Test("should reserve a section height that is a multiple of the largest spacing token")
  func shouldReserveASectionHeightThatIsAMultipleOfTheLargestSpacingToken() {
    #expect(ShadowLoadingMetrics.sectionHeight == Spacing.space10 * 4)
  }

  @Test("should distinguish a filling pane from a section")
  func shouldDistinguishAFillingPaneFromASection() {
    #expect(ShadowLoading.Extent.fill != ShadowLoading.Extent.section)
  }
}
