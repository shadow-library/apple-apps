import CoreGraphics
import ReaderCore
import Testing

@testable import Reader

@Suite("Picture zoom", TestTimeLimit.quick)
struct PictureZoomTests {
  private let zoom = PictureZoom(picture: CGSize(width: 800, height: 400), area: CGRect(x: 0, y: 100, width: 400, height: 600))

  @Test("should size the picture to what is seen of it")
  func shouldFit() {
    #expect(zoom.size(at: 1) == CGSize(width: 400, height: 200))
    #expect(PictureZoom(picture: .zero, area: CGRect(x: 0, y: 0, width: 400, height: 600)).size(at: 2) == .zero)
  }

  @Test("should center the picture in the area below the bar while it fits")
  func shouldCenter() {
    #expect(zoom.origin(at: 1) == CGPoint(x: 0, y: 300))
    #expect(zoom.origin(at: 4) == CGPoint(x: 0, y: 100))
  }

  @Test("should keep the tapped part of the picture under the finger")
  func shouldKeepPoint() {
    let offset = zoom.offset(placing: CGPoint(x: 300, y: 100), under: CGPoint(x: 300, y: 400), at: 4)

    #expect(offset == CGPoint(x: 900, y: 0))
  }

  @Test("should never scroll past the picture's edge")
  func shouldStayInside() {
    #expect(zoom.offset(placing: CGPoint(x: 400, y: 200), under: CGPoint(x: 300, y: 300), at: 4) == CGPoint(x: 1200, y: 100))
    #expect(zoom.offset(placing: .zero, under: CGPoint(x: 100, y: 400), at: 4) == CGPoint(x: 0, y: -100))
  }

  @Test("should center the picture again once it fits")
  func shouldReturn() {
    #expect(zoom.offset(placing: CGPoint(x: 300, y: 100), under: CGPoint(x: 300, y: 400), at: 1) == CGPoint(x: 0, y: -300))
  }
}
