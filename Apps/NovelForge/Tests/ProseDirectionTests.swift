import ShadowTestSupport
import SwiftUI
import Testing

@testable import NovelForge

@Suite("ProseDirection", TestTimeLimit.standard)
struct ProseDirectionTests {
  @Test(arguments: [
    ("The lamp went out.", LayoutDirection.leftToRight), ("كان الليل هادئا", .rightToLeft), ("הלילה היה שקט", .rightToLeft), ("“١٢” كان", .rightToLeft),
    ("12. The door", .leftToRight),
  ])
  func shouldFollowTheFirstLetter(text: String, direction: LayoutDirection) {
    #expect(ProseDirection.natural(of: text) == direction)
  }

  @Test func shouldLeaveTextWithoutLettersToTheInterface() {
    #expect(ProseDirection.natural(of: "…") == nil && ProseDirection.natural(of: "") == nil)
  }
}
