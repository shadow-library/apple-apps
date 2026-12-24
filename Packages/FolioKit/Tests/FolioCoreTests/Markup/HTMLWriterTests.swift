import Foundation
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("HTML writing", TestTimeLimit.quick)
struct HTMLWriterTests {
  private func document(_ branches: [BlockBranch], _ change: (inout HTMLWriter.Options) -> Void = { _ in }) -> String {
    var options = HTMLWriter.Options()
    options.links = MarkupWorld.links
    change(&options)
    return HTMLWriter.document(branches, options: options)
  }

  /// What stands in the page's `main` element.
  private func body(_ branches: [BlockBranch], _ change: (inout HTMLWriter.Options) -> Void = { _ in }) -> String {
    let text = document(branches, change)
    return String(text.components(separatedBy: "<main>\n").last?.components(separatedBy: "</main>").first ?? "")
  }

  @Test func shouldPlaceANarrowPicture() {
    func image(_ alignment: BlockAlignment, _ width: Int?) -> String {
      body([
        BlockBranch(
          .with(.image) { attributes in
            attributes.file = MarkupWorld.file("a.png")
            attributes.alignment = alignment
            attributes.widthPermille = width
          })
      ])
    }
    #expect(!image(.leading, nil).contains("style="))
    #expect(image(.leading, 500).contains("style=\"width:50%\""))
    #expect(image(.center, 500).contains("style=\"width:50%;display:block;margin-inline:auto\""))
    #expect(image(.trailing, nil).contains("style=\"display:block;margin-inline:auto 0\""))
  }

  @Test func shouldReadBackAPageWithAllItsParts() throws {
    var writing = HTMLWriter.Options()
    writing.title = "Trip <1>"
    writing.icon = .symbol("airplane", .blue)
    writing.cover = MarkupWorld.file("cover.jpg")
    writing.summary = "Four \"days\""
    writing.language = "en-US"
    writing.meta = [MarkupField("author", "Ada & Alan")]
    writing.links = MarkupWorld.links
    writing.properties = HTMLTable(
      role: .properties, columns: [.init(name: "Tags", type: .multiSelect), .init(name: "Done", type: .checkbox), .init(name: "Note")],
      rows: [
        [
          HTMLCell(text: "A, B", options: [.init(name: "A", color: .teal), .init(name: "B")]), HTMLCell(text: "☑", isChecked: true),
          HTMLCell(text: SamplePage.text("words", .bold)),
        ]
      ])
    let read = try HTMLReader.document(HTMLWriter.document(SamplePage.branches, options: writing))
    #expect(read.title == writing.title)
    #expect(read.icon == writing.icon)
    #expect(read.cover == writing.cover)
    #expect(read.summary == writing.summary)
    #expect(read.language == writing.language)
    #expect(read.meta["author"]?.text == "Ada & Alan")
    #expect(read.tables == writing.properties.map { [$0] })
    expect(outline(read.branches), is: outline(SamplePage.branches))
  }

  @Test func shouldEscapeEverythingTheOwnerWrote() throws {
    let evil = "</title><script>alert('1')</script>\"&"
    let words = RichText(evil, InlineStyle(target: .url("https://a.example/\"><script>1</script>")))
    var branches: [BlockBranch] = BlockType.allCases.map { type in
      BlockBranch(
        SamplePage.block(type, words) { block in
          block.attributes.caption = words
          block.attributes.icon = .emoji(evil)
          block.attributes.language = evil
          block.attributes.url = "https://a.example/\"><script>"
          block.attributes.linkTitle = evil
          block.attributes.linkSummary = evil
          block.attributes.page = MarkupWorld.page
          block.attributes.file = FileReference(blob: MarkupWorld.blob("x"), name: evil, type: "public.png", bytes: 1)
          block.attributes.cells = ["c1": words]
        })
    }
    branches.append(SamplePage.table([[words]]))
    let text = document(branches) { options in
      options.title = evil
      options.summary = evil
      options.language = evil
      options.meta = [MarkupField(evil, evil)]
      options.style = .linked(evil)
      options.links.page = { _, _ in MarkupLink(address: "p.html?\"><script>", title: evil) }
      options.links.file = { "files/" + $0.name }
      options.properties = HTMLTable(role: .properties, columns: [.init(name: evil), .init(name: evil)], rows: [[HTMLCell(text: words), HTMLCell(options: [.init(name: evil)])]])
    }
    #expect(!text.contains("<script"))
    #expect(!HTMLWriter.fragment(branches).contains("<script"))
  }

  @Test func shouldStandOnItsOwn() {
    let text = document(SamplePage.branches) { $0.language = "it" }
    #expect(text.hasPrefix("<!DOCTYPE html>\n<html lang=\"it\">\n<head>\n<meta charset=\"utf-8\">"))
    #expect(text.contains("<style>") && text.contains("prefers-color-scheme: dark") && text.contains("@media print"))
    #expect(!text.contains("<script") && !text.contains("<link") && !text.contains("@import"))
    let linked = document([]) { $0.style = .linked("../style.css") }
    #expect(linked.contains("<link rel=\"stylesheet\" href=\"../style.css\">") && !linked.contains("<style>"))
  }

  @Test func shouldNameHeadingsForLinksAndTheContents() {
    let heading = SamplePage.block(.heading2, "Sub <1>")
    let line = Block(.paragraph, "Target")
    let text = body([BlockBranch(SamplePage.block(.contents)), BlockBranch(heading), BlockBranch(line), BlockBranch(line)]) { options in
      options.title = "Page"
      options.anchors = [line.id]
    }
    let anchor = HTMLWriter.anchor(of: heading.id)
    #expect(text.contains("<li class=\"level-2\"><a href=\"#\(anchor)\">Sub &lt;1&gt;</a></li>"))
    #expect(text.contains("<h3 id=\"\(anchor)\" class=\"heading-2\">Sub &lt;1&gt;</h3>"))
    #expect(text.components(separatedBy: "id=\"\(HTMLWriter.anchor(of: line.id))\"").count == 2)
    #expect(body([BlockBranch(heading)]).hasPrefix("<h2 id="))
  }

  @Test func shouldDescribeTablesAndCheckBoxes() {
    var table = SamplePage.table([["Day", "Plan"], ["1", "Fly"]])
    table.block.attributes.hasHeaderColumn = true
    let text = body([table, BlockBranch(SamplePage.block(.todo, "Pack") { $0.isChecked = true })])
    #expect(text.contains("<tr><th scope=\"col\">Day</th><th scope=\"col\">Plan</th></tr>"))
    #expect(text.contains("<tr><th scope=\"row\">1</th><td>Fly</td></tr>"))
    #expect(text.contains("<li><label><input type=\"checkbox\" disabled checked> Pack</label></li>"))
  }

  @Test func shouldKeepSpacesABrowserWouldDrop() throws {
    for words in ["  two  ", "a\tb", "line\n", "\n", "", " ", "a \n b"] {
      let html = HTMLWriter.document([BlockBranch(Block(.paragraph, RichText(words)))])
      #expect(try HTMLReader.read(html).branches.map(\.block.text.plain) == [words], "\(html)")
    }
    #expect(body([BlockBranch(Block(.paragraph, "plain words"))]) == "<p>plain words</p>\n")
  }

  @Test func shouldWriteAPieceForOtherPrograms() throws {
    let words = SamplePage.text("red", color: .red) + SamplePage.text(" marked", highlight: .green)
    let html = HTMLWriter.fragment([BlockBranch(SamplePage.block(.paragraph, words)), BlockBranch(SamplePage.block(.heading1, "Head"))])
    #expect(html.hasPrefix("<meta charset=\"utf-8\">\n<p><span"))
    #expect(!html.contains("folio-") && !html.contains(" id="))
    #expect(html.contains("<h1>Head</h1>"))
    expect(try HTMLReader.outline(html), is: "paragraph {.red:red}{=green: marked}\nheading_1 Head")
    for color in FolioColor.allCases {
      let html = HTMLWriter.fragment([BlockBranch(Block(.paragraph, SamplePage.text("a", color: color) + SamplePage.text("b", highlight: color)))])
      expect(try HTMLReader.outline(html), is: "paragraph {.\(color):a}{=\(color):b}")
    }
  }

  @Test func shouldSayTheNameOfAFileThatIsNotThere() {
    let block = SamplePage.block(.image) { $0.attributes.file = MarkupWorld.file("a.png") }
    #expect(body([BlockBranch(block)]) { $0.links.file = { _ in nil } } == "<figure class=\"image\">a.png</figure>\n")
  }

  @Test func shouldShowWhatABlockShowsAndEnd() {
    let synced = SamplePage.block(.synced)
    let shown = [BlockBranch(SamplePage.block(.bulleted, "b")), BlockBranch(synced)]
    let text = body([BlockBranch(SamplePage.block(.bulleted, "a")), BlockBranch(synced), BlockBranch(SamplePage.block(.bulleted, "c"))]) { $0.links.expansion = { _ in shown } }
    #expect(text == "<ul>\n<li>a</li>\n<li>b</li>\n<li>c</li>\n</ul>\n")
  }

  @Test func shouldWriteNothingForNothing() {
    #expect(body([]).isEmpty)
    #expect(HTMLWriter.fragment([]) == "<meta charset=\"utf-8\">\n")
  }
}
