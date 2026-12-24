import FolioCore
import ShadowCore
import ShadowTestSupport
import Testing

@Suite("Block attributes", TestTimeLimit.quick)
struct BlockAttributesTests {
  @Test func shouldKeepWhereAPictureStands() {
    var attributes = BlockAttributes()
    #expect(attributes.alignment == .leading)
    attributes.alignment = .center
    #expect(attributes.members["align"] == .string("center"))
    attributes.alignment = .leading
    #expect(attributes.members.isEmpty)
  }

  @Test func shouldKeepAPlaceItDoesNotKnowUntilAnotherIsChosen() {
    var attributes = BlockAttributes()
    attributes.members["align"] = .string("wrapped")
    #expect(attributes.alignment == .leading)
    attributes.caption = RichText("Kept")
    #expect(attributes.members["align"] == .string("wrapped"))
    attributes.alignment = .trailing
    #expect(attributes.alignment == .trailing)
  }
}
