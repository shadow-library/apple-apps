import SwiftUI
import Testing

@testable import ShadowDesignSystem

@MainActor
@Suite("Button row")
struct ShadowButtonRowTests {
  private static func size(of row: some View, width: CGFloat) -> CGSize {
    let renderer = ImageRenderer(content: row.frame(width: width, alignment: .leading))
    renderer.scale = 1
    return renderer.cgImage.map { CGSize(width: $0.width, height: $0.height) } ?? .zero
  }

  private static func row(fillsWidth: Bool) -> some View {
    ShadowButtonRow(spacing: 10, fillsWidth: fillsWidth) {
      Color.red.frame(minWidth: 100, idealWidth: 100, maxWidth: .infinity).frame(height: 40)
      Color.blue.frame(minWidth: 60, idealWidth: 60, maxWidth: .infinity).frame(height: 40)
    }
  }

  @Test("should stay a row while every button keeps its own width, and an equal row while the widest fits its share")
  func fits() {
    #expect(ShadowButtonRow.fits(widths: [100, 60], spacing: 10, fillsWidth: false, in: 170))
    #expect(!ShadowButtonRow.fits(widths: [100, 60], spacing: 10, fillsWidth: false, in: 160))
    #expect(!ShadowButtonRow.fits(widths: [100, 60], spacing: 10, fillsWidth: true, in: 170))
    #expect(ShadowButtonRow.fits(widths: [100, 60], spacing: 10, fillsWidth: true, in: 210))
  }

  @Test("should stack the buttons once they no longer fit beside each other")
  func stacks() {
    #expect(Self.size(of: Self.row(fillsWidth: false), width: 200).height == 40)
    #expect(Self.size(of: Self.row(fillsWidth: false), width: 150).height == 90)
    #expect(Self.size(of: Self.row(fillsWidth: true), width: 180).height == 90)
  }
}
