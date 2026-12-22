import Foundation
import Testing

@testable import NovelForgeCore

@Suite("Image markup", TestTimeLimit.quick)
struct ImageMarkupTests {
  @Test func shouldWriteACaptionThatReadsBackAsItself() {
    let record = ImageRecord(novel: UUID(), image: "ab-1", role: .known(.scene), chapter: 1, blob: "", contentType: "image/png", byteCount: 1, caption: "A [red]\n gate")
    #expect(ImageMarkup.markdown(for: record) == "![A \\[red\\] gate](image:ab-1)")
    #expect(ImageMarkup.images(in: ImageMarkup.markdown(for: record)) == ["ab-1"])
  }

  @Test(arguments: [
    ("![a](image:1)", ""), ("One.\n\n![a](image:1)\n\nTwo.", "One.\n\nTwo."), ("One ![a](image:1) two.", "One  two."), ("![a](images/x.png)", "![a](images/x.png)"),
    ("[a](image:1)", "[a](image:1)"), ("One.\n![a](image:1)\nTwo.", "One.\nTwo."),
  ])
  func shouldRemoveOnlyPlacedImages(_ markdown: String, _ expected: String) {
    #expect(ImageMarkup.removing(from: markdown) == expected)
  }

  @Test func shouldNameATarget() {
    #expect(ImageMarkup.image(fromTarget: ImageMarkup.target(of: "k")) == "k")
    #expect(ImageMarkup.image(fromTarget: "images/k.png") == nil)
  }
}
