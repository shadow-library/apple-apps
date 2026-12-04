import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import ShadowUITesting

@Suite("BlankFrame", TestTimeLimit.quick)
struct BlankFrameTests {
  private static let width = 120
  private static let height = 260

  private static func frame(fill: UInt8 = 0, marks: [(x: Range<Int>, y: Range<Int>)] = []) -> RGBAPixels {
    var bytes = [UInt8](repeating: 255, count: width * height * 4)
    for offset in stride(from: 0, to: bytes.count, by: 4) { for channel in 0..<3 { bytes[offset + channel] = fill } }
    for mark in marks {
      for y in mark.y {
        for x in mark.x {
          for channel in 0..<3 { bytes[(y * width + x) * 4 + channel] = fill &+ 128 }
        }
      }
    }
    return RGBAPixels(width: width, height: height, bytes: bytes)
  }

  private static func png(_ pixels: RGBAPixels) throws -> Data {
    let provider = try #require(CGDataProvider(data: Data(pixels.bytes) as CFData))
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let image = try #require(
      CGImage(
        width: pixels.width, height: pixels.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: pixels.width * 4, space: space,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
  }

  @Test("should call a frame of one colour blank, in light and dark")
  func shouldFindAOneColourFrameBlank() throws {
    #expect(BlankFrame.isBlank(png: try Self.png(Self.frame(fill: 0))))
    #expect(BlankFrame.isBlank(png: try Self.png(Self.frame(fill: 242))))
  }

  @Test("should call a frame blank when only its status bar, home indicator and resize grabber are drawn")
  func shouldIgnoreTheSystemChrome() throws {
    #expect(BlankFrame.isBlank(png: try Self.png(Self.frame(marks: [(x: 4..<40, y: 2..<16), (x: 30..<90, y: 252..<255), (x: 110..<118, y: 250..<258)]))))
  }

  @Test("should not call a frame blank once a line of text is drawn below the status bar")
  func shouldFindDrawnContent() throws {
    #expect(!BlankFrame.isBlank(png: try Self.png(Self.frame(marks: [(x: 10..<70, y: 40..<46)]))))
    #expect(!BlankFrame.isBlank(Self.frame(marks: [(x: 0..<1, y: 21..<260)])))
  }

  @Test("should not call a frame blank because of a stray pixel, nor one it cannot read")
  func shouldToleratePixelNoiseAndRefuseUnreadableData() {
    #expect(BlankFrame.isBlank(Self.frame(marks: [(x: 60..<62, y: 200..<201)])))
    #expect(!BlankFrame.isBlank(png: Data([1, 2, 3])))
  }
}
