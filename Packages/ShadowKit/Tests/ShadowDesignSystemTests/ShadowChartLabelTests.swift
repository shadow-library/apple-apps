import Charts
import SwiftUI
import Testing

@testable import ShadowDesignSystem

@MainActor
@Suite("Chart labels")
struct ShadowChartLabelTests {
  private static let days = ["Mon", "Tue", "Wed", "Thu"]
  private static let size = CGSize(width: 300, height: 200)

  @Test("should centre a callout over its point and keep it inside the chart")
  func placement() {
    let size = CGSize(width: 80, height: 30)
    func x(_ point: CGFloat, _ alignment: HorizontalAlignment) -> CGFloat {
      ShadowChartLabelPlacement.origin(for: size, above: CGPoint(x: point, y: 50), gap: 4, alignment: alignment, in: 300).x
    }
    #expect(x(150, .center) == 110)
    #expect(x(10, .center) == 0)
    #expect(x(290, .center) == 220)
    #expect(x(290, .trailing) == 210)
    #expect(ShadowChartLabelPlacement.origin(for: size, above: CGPoint(x: 150, y: 50), gap: 4, alignment: .center, in: 300).y == 16)
  }

  @Test("should thin the axes only at accessibility sizes")
  func axisDensity() {
    #expect(ShadowChartAxisDensity(isAccessibilitySize: false).xMarks == 4)
    #expect(!ShadowChartAxisDensity(isAccessibilitySize: false).hidesCollidingLabels)
    #expect(ShadowChartAxisDensity(isAccessibilitySize: true).xMarks == 2)
    #expect(ShadowChartAxisDensity(isAccessibilitySize: true).hidesCollidingLabels)
  }

  @Test("should draw the callout above the rule of the chosen day", arguments: ["Mon", "Wed"])
  func calloutFollowsTheRule(day: String) throws {
    let chart = Chart {
      ForEach(Self.days, id: \.self) { BarMark(x: .value("Day", $0), y: .value("Count", 0)) }
      RuleMark(x: .value("Day", day)).foregroundStyle(Color(red: 0, green: 0, blue: 1)).lineStyle(StrokeStyle(lineWidth: 4))
    }
    .chartXScale(domain: Self.days)
    .chartYScale(domain: 0...10)
    .chartXAxis(.hidden)
    .chartYAxis(.hidden)
    .shadowChartCallout(x: day) { Color(red: 1, green: 0, blue: 0).frame(width: 20, height: 20) }
    .frame(width: Self.size.width, height: Self.size.height)
    .padding(.top, 40)
    .background(Color.white)

    let image = try #require(PixelImage(chart))
    let callout = try #require(image.columns { $0.red > 200 && $0.blue < 80 && $0.green < 80 })
    let rule = try #require(image.columns { $0.blue > 200 && $0.red < 80 && $0.green < 80 })
    #expect(abs(callout.middle - rule.middle) <= 1.5)
  }
}

private struct PixelImage {
  struct Pixel {
    let red: UInt8
    let green: UInt8
    let blue: UInt8
  }

  let width: Int
  let height: Int
  let data: [UInt8]

  @MainActor
  init?(_ view: some View) {
    let renderer = ImageRenderer(content: view)
    renderer.scale = 1
    guard let image = renderer.cgImage else { return nil }
    var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let isDrawn = data.withUnsafeMutableBytes { buffer -> Bool in
      let context = CGContext(
        data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
      return context != nil
    }
    guard isDrawn else { return nil }
    self.data = data
    width = image.width
    height = image.height
  }

  func columns(where matches: (Pixel) -> Bool) -> (middle: Double, count: Int)? {
    let hits = (0..<width).filter { x in
      (0..<height).contains { y in
        let start = (y * width + x) * 4
        return matches(Pixel(red: data[start], green: data[start + 1], blue: data[start + 2]))
      }
    }
    guard let first = hits.first, let last = hits.last else { return nil }
    return (Double(first + last) / 2, hits.count)
  }
}
