import Foundation
import ImageIO
import Testing

@testable import ShadowCore

@Suite("UI test picture", TestTimeLimit.quick)
struct UITestPictureTests {
  @Test("should paint a PNG the system decodes, the same every time")
  func shouldPaintADecodablePicture() throws {
    let picture = UITestPicture(width: 240, height: 160, sky: .init(20, 30, 60), horizon: .init(240, 180, 90), land: .init(10, 20, 20))
    let png = picture.png
    let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    #expect(image.width == 240 && image.height == 160)
    #expect(picture.png == png)
  }
}
