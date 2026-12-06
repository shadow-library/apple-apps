import ShadowDesignSystem
import Testing

@Suite("CoverPalette")
struct CoverPaletteTests {
  @Test("should offer six palettes")
  func offersSixPalettes() {
    #expect(CoverPalette.all.count == 6)
  }

  @Test("should pick the same palette for the same index and wrap around", arguments: [0, 1, 5, 6, 7, 1000, Int.max])
  func wrapsDeterministically(index: Int) {
    #expect(CoverPalette.pair(at: index) == CoverPalette.pair(at: index))
    #expect(CoverPalette.pair(at: index) == CoverPalette.all[index % 6])
  }

  @Test("should wrap negative indices into range", arguments: [-1, -6, -7, Int.min])
  func wrapsNegativeIndices(index: Int) {
    #expect(CoverPalette.all.contains(CoverPalette.pair(at: index)))
  }

  @Test("should give every palette distinct grounds")
  func distinctGrounds() {
    #expect(Set(CoverPalette.all.map(\.ground)).count == CoverPalette.all.count)
  }
}
