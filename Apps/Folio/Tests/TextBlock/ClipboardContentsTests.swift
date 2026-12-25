import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Text pasteboard", TestTimeLimit.quick)
struct ClipboardContentsTests {
  private func contents(text: String? = nil, html: String? = nil, url: String? = nil, blocks: Data? = nil, picture: Bool = false) -> ClipboardContents {
    var contents = ClipboardContents()
    contents.items = PasteboardItems(blocks: blocks, html: html.map { Data($0.utf8) }, text: text, url: url)
    if picture { contents.picture = ClipboardContents.Picture(data: Data([1]), type: "public.png") }
    return contents
  }

  @Test func shouldKeepTheStyleOfItsOwnWords() throws {
    let text = "One " + RichText("two", InlineStyle(marks: .bold))
    let words = ClipboardWords(text)
    #expect(words.plain == "One two")
    #expect(words.html.contains("<strong>two</strong>") || words.html.contains("<b>two</b>"))
    let pasted = try contents(text: words.plain, html: words.html, blocks: words.blocks).content(for: .body, overWords: false, isPlain: false)
    guard case .blocks(let blocks) = pasted else { return #expect(Bool(false)) }
    #expect(blocks.map(\.block.text) == [text])
  }

  @Test func shouldTakeTheStyleOfTheWordsAroundPlainWords() throws {
    #expect(try contents(text: "two words").content(for: .body, overWords: false, isPlain: false) == .plain("two words"))
  }

  @Test func shouldReadLinesAsBlocksButNotInAField() throws {
    let pasted = contents(text: "# One\n\nTwo")
    guard case .blocks(let blocks) = try pasted.content(for: .body, overWords: false, isPlain: false) else { return #expect(Bool(false)) }
    #expect(blocks.count == 2)
    #expect(try contents(text: "One\nTwo").content(for: .cell, overWords: false, isPlain: false) == .plain("One\nTwo"))
    #expect(try pasted.content(for: .code, overWords: false, isPlain: false) == .plain("# One\n\nTwo"))
    #expect(try pasted.content(for: .body, overWords: false, isPlain: true) == .plain("# One\n\nTwo"))
  }

  @Test func shouldLinkSelectedWordsToAPastedAddress() throws {
    let url = try #require(URL(string: "https://example.com/a"))
    #expect(try contents(text: "https://example.com/a").content(for: .body, overWords: true, isPlain: false) == .url(url))
    #expect(try contents(text: "two words").content(for: .body, overWords: true, isPlain: false) == .plain("two words"))
  }

  @Test func shouldTakeAPictureOnlyWhenNoWordsCameWithIt() throws {
    #expect(try contents(picture: true).content(for: .body, overWords: false, isPlain: false) == .image(Data([1]), type: "public.png"))
    #expect(try contents(text: "word", picture: true).content(for: .body, overWords: false, isPlain: false) == .plain("word"))
  }

  @Test func shouldTakeFilesBeforeTheirNames() throws {
    var pasted = contents(text: "a.pdf")
    pasted.files = [URL(filePath: "/tmp/a.pdf")]
    #expect(try pasted.content(for: .body, overWords: false, isPlain: false) == .files(pasted.files))
  }

  @Test func shouldTakeNothingFromAnEmptyPasteboard() throws {
    #expect(contents().isEmpty)
    #expect(try contents().content(for: .body, overWords: false, isPlain: false) == nil)
  }

  @Test func shouldTakeWhatAnotherAppHandsOver() throws {
    var pasted = contents()
    pasted.provided = try #require(ProvidedFiles([.promised { .data(Data(), type: "com.adobe.pdf", name: nil) }]))
    #expect(!pasted.isEmpty)
    guard case .provided(let files) = try pasted.content(for: .body, overWords: false, isPlain: false) else { return #expect(Bool(false)) }
    #expect(files.sources.count == 1 && files == pasted.provided)
    #expect(try pasted.content(for: .code, overWords: false, isPlain: false) == nil)
    #expect(ProvidedFiles([]) == nil)
  }
}
