import CoreGraphics
import FolioCore
import Foundation
import ShadowSync
import Testing

@testable import Folio

@Suite("Laying out a print document", TestTimeLimit.standard)
@MainActor
struct PrintLayoutTests {
  private func document(_ markdown: String, title: String = "Plan", inside: [String] = [], language: String = "en_US") async throws -> PrintDocument {
    let bench = try TransferBench()
    let workspace = try bench.workspace("Notes")
    let page = try await PageWrites(workspace).createPage(PageDraft(title: title, blocks: try MarkdownReader.read(markdown).branches)).page
    for title in inside { _ = try await bench.page(title, in: workspace, .page(page)) }
    return try await ExportJob.exporter(workspace, locale: Locale(identifier: language)).printDocument(.pages([page], withSubpages: true))
  }

  private func layout(_ document: PrintDocument, hasContents: Bool = false, size: CGSize = CGSize(width: 400, height: 300)) throws -> PrintedSheets {
    try PrintLayout.sheets(of: document, hasContents: hasContents, composer: PrintBench.composer(size, language: document.language))
  }

  @Test("should print every word once and number the sheets")
  func shouldPrintEverything() async throws {
    let document = try await document(PrintBench.sample)
    let sheets = try layout(document).sheets
    #expect(sheets.count > 1)
    let lines = sheets.flatMap(PrintBench.lines)
    for words in ["Beginning", "First", "Inside", "Second", "One", "Two", "Done", "Open", "let value = 1", "Number", "End", "مرحبا بالعالم"] {
      #expect(lines.filter { $0 == words }.count == 1, "\(words)")
    }
    for (index, marks) in sheets.enumerated() {
      let last = try #require(PrintBench.lines(marks).first { $0 == "\(index + 1)" })
      #expect(last == "\(index + 1)")
      #expect(marks.allSatisfy { $0.frame.minX >= -0.1 && $0.frame.maxX <= 400.1 })
    }
    // From the second sheet on the page’s name stands beside the number.
    #expect(sheets.map { PrintBench.lines($0).filter { $0 == "Plan" }.count } == sheets.map { _ in 1 })
  }

  @Test("should lead from links and the table of contents to their places")
  func shouldKnowPlaces() async throws {
    let document = try await document(PrintBench.sample, inside: ["Part", "Other part"])
    let printed = try layout(document, hasContents: true)
    let targets = printed.sheets.flatMap { $0 }.compactMap { mark -> PrintLink? in if case .link(let link) = mark.shape { link } else { nil } }
    let linked = printed.sheets.joined().compactMap { mark in if case .line(let paragraph, _) = mark.shape { paragraph.runs.first { $0.link != nil } } else { nil } }
    #expect(linked.contains { $0.text == "link" && $0.link == .address("https://example.com") })
    #expect(document.contents.count >= 5)
    for entry in document.contents {
      #expect(targets.contains(.place(entry.place)))
      let place = try #require(printed.places[entry.place])
      #expect(place.sheet > 0 && place.y >= 0 && place.y < 300)
      if entry.isPage { #expect(place.y == 0) }
    }
    let numbers = try #require(printed.sheets.first).filter { if case .number = $0.shape { true } else { false } }
    #expect(numbers.count == document.contents.count)
  }

  @Test("should set words that run to the left at the right")
  func shouldMirror() async throws {
    let document = try await document("- مرحبا\n\nHello\n\nمرحبا بالعالم", language: "en_US")
    let marks = try #require(try layout(document).sheets.first)
    func paragraph(_ words: String) throws -> PrintParagraph {
      let found = marks.compactMap { mark -> PrintParagraph? in if case .line(let paragraph, _) = mark.shape, paragraph.text == words { paragraph } else { nil } }
      return try #require(found.first)
    }
    #expect(try paragraph("مرحبا").isRightToLeft)
    #expect(try paragraph("مرحبا بالعالم").isRightToLeft)
    #expect(try !paragraph("Hello").isRightToLeft)
    let bullet = try #require(marks.first { if case .bullet = $0.shape { true } else { false } })
    #expect(bullet.frame.minX > 350)
  }

  @Test("should keep a long table’s heading and every row")
  func shouldPrintLongTables() async throws {
    let rows = (1...80).map { "| Row \($0) | \($0 * 7) |" }.joined(separator: "\n")
    let sheets = try layout(try await document("| Name | Number |\n| --- | --- |\n" + rows)).sheets
    #expect(sheets.count > 3)
    #expect(sheets.allSatisfy { PrintBench.lines($0).filter { $0 == "Number" }.count == 1 })
    let lines = sheets.flatMap(PrintBench.lines)
    #expect((1...80).allSatisfy { index in lines.filter { $0 == "Row \(index)" }.count == 1 })
  }

  @Test("should go on below with the columns a sheet has no room for, and name the rows again")
  func shouldPrintWideTables() async throws {
    let names = (1...24).map { "Column \($0)" }
    let rows = (1...6).map { row in "| Row \(row) | " + (2...24).map { "words \(row) of \($0)" }.joined(separator: " | ") + " |" }
    let markdown = (["| " + names.joined(separator: " | ") + " |", "|" + String(repeating: " --- |", count: 24)] + rows).joined(separator: "\n")
    let sheets = try layout(try await document(markdown)).sheets
    let paragraphs = sheets.joined().compactMap { mark in if case .line(let paragraph, let line) = mark.shape, line.range.lowerBound == 0 { paragraph.text } else { nil } }
    let bands = paragraphs.filter { $0 == "Column 1" }.count
    #expect(bands > 1)
    #expect(names.dropFirst().allSatisfy { name in paragraphs.filter { $0 == name }.count >= 1 })
    #expect((1...6).allSatisfy { row in (2...24).allSatisfy { column in paragraphs.filter { $0 == "words \(row) of \(column)" }.count == 1 } })
    #expect((1...6).allSatisfy { row in paragraphs.filter { $0 == "Row \(row)" }.count >= 2 })
    // No line is narrower than a few letters, which one letter below the other would be.
    let widths = sheets.joined().compactMap { mark in if case .line(let paragraph, let line) = mark.shape, paragraph.text.hasPrefix("words") { line.range.count } else { nil } }
    #expect(widths.allSatisfy { $0 >= 2 } && widths.max() ?? 0 >= 5)
    #expect(sheets.joined().allSatisfy { $0.frame.minX >= -0.1 && $0.frame.maxX <= 400.1 })
  }

  @Test("should keep a picture whole, no larger than a sheet, and where it stands")
  func shouldPlacePictures() async throws {
    let bench = try TransferBench()
    let workspace = try bench.workspace("Notes")
    let blob = BlobID.random()
    let branches = BlockAlignment.allCases.map { alignment in
      var block = Block(.image)
      block.attributes.file = FileReference(blob: blob, name: "Tower.png", type: "public.png", bytes: 5, width: 200, height: 2000)
      block.attributes.alignment = alignment
      return BlockBranch(block)
    }
    let page = try await PageWrites(workspace).createPage(PageDraft(title: "Plan", blocks: branches)).page
    let document = try await ExportJob.exporter(workspace).printDocument(.pages([page], withSubpages: false))
    let composer = PrintBench.composer(CGSize(width: 400, height: 300), pictures: [blob: CGSize(width: 200, height: 2000)])
    let sheets = try PrintLayout.sheets(of: document, hasContents: false, composer: composer).sheets
    let frames = sheets.map { $0.compactMap { if case .picture = $0.shape { $0.frame } else { nil } } }
    let placed = frames.joined()
    #expect(placed.count == 3 && frames.allSatisfy { $0.count <= 1 })
    #expect(placed.allSatisfy { $0.height == 234 && $0.maxY <= 300 && ($0.width - 23.4).magnitude < 0.01 })
    #expect(zip(placed, [0, 188.3, 376.6]).allSatisfy { ($0.minX - $1).magnitude < 0.01 })
  }

  /// On a worker thread as in the app, whose stack is small on Apple’s systems.
  @Test("should print blocks nested as deep as they go")
  func shouldPrintWhatIsNestedDeeply() async throws {
    let holders: [BlockType] = [.callout, .quote, .toggle, .bulleted, .numbered, .todo]
    var branch = BlockBranch(Block(.paragraph, "w0."))
    for level in 1..<60 { branch = BlockBranch(Block(holders[level % holders.count], RichText("w\(level).")), [branch]) }
    let bench = try TransferBench()
    let workspace = try bench.workspace("Notes")
    let page = try await PageWrites(workspace).createPage(PageDraft(title: "Deep", blocks: [branch])).page
    let document = try await ExportJob.exporter(workspace, locale: Locale(identifier: "en_US")).printDocument(.pages([page], withSubpages: true))
    let composer = PrintBench.composer(CGSize(width: 500, height: 700), language: document.language)
    let printed = try await Task.detached { try PrintLayout.sheets(of: document, hasContents: false, composer: composer) }.value
    let words = printed.sheets.flatMap(PrintBench.lines).joined()
    #expect((0..<60).filter { !words.contains("w\($0).") } == [])
    #expect(printed.sheets.joined().allSatisfy { $0.frame.width >= 0 && $0.frame.minX >= -0.1 && $0.frame.maxX <= 500.1 })
  }

  @Test("should make one sheet of a page with nothing on it")
  func shouldPrintAnEmptyPage() async throws {
    let printed = try layout(try await document(""), hasContents: true)
    #expect(printed.sheets.count == 1)
  }

  @Test("should nest an outline by its depth, whatever levels are skipped")
  func shouldMakeAnOutline() async throws {
    let document = try await document("# One\n\n### Deep\n\n## Middle\n\n# Two", inside: ["Part"])
    let outline = PrintOutline.tree(document.contents)
    let page = try #require(outline.first)
    #expect(outline.count == 1 && page.title == "Plan")
    #expect(page.children.map(\.title) == ["One", "Two", "Part"])
    #expect(page.children.first?.children.map(\.title) == ["Deep", "Middle"])
  }

  @Test("should lead an entry of the outline to its sheet, with a little of what is above it")
  func shouldPlaceAnOutline() {
    let page = PrintPlace.page(PageID.new())
    let entry = PrintOutline(title: "One", place: page).entry([page: PrintedSheets.Place(sheet: 2, y: 100)], on: SheetSetup(paper: .letter))
    #expect(entry == PDFOutlineEntry(title: "One", sheet: 2, top: 643))
  }

  @Test("should lead an entry of the outline nowhere when its place is on no sheet")
  func shouldPlaceNothing() {
    let entry = PrintOutline(title: "One", place: .page(PageID.new())).entry([:], on: SheetSetup())
    #expect(entry == PDFOutlineEntry(title: "One", sheet: nil, top: 0))
  }

  @Test("should turn tabs into the spaces they take up")
  func shouldExpandTabs() {
    let width = CodeIndent.width
    #expect(PrintComposer.expandingTabs("a\tb\n\tc") == "a" + String(repeating: " ", count: width - 1) + "b\n" + String(repeating: " ", count: width) + "c")
  }

  @Test("should give a table’s columns the room they need, the widest giving way first")
  func shouldFitColumns() {
    #expect(PrintColumnWidths.fitting([50, 100], isOpen: [false, false], in: 300) == [50, 100])
    #expect(PrintColumnWidths.fitting([50, 100], isOpen: [false, true], in: 300) == [50, 250])
    #expect(PrintColumnWidths.fitting([50, 400, 300], isOpen: [true, true, true], in: 350) == [50, 150, 150])
    #expect(PrintColumnWidths.fitting([200, 200], isOpen: [true, true], in: 100) == [50, 50])
    #expect(PrintColumnWidths.fitting([], isOpen: [], in: 100).isEmpty)
    #expect(PrintColumnWidths.scale([500, 500], enough: 60, in: 300) == 1)
    #expect(PrintColumnWidths.scale(Array(repeating: 100, count: 10), enough: 60, in: 300) == 0.68)
  }

  @Test("should put no more columns beside one another than can be read")
  func shouldPartColumns() {
    #expect(PrintColumnWidths.bands([500, 500], enough: 60, in: 50) == [[0, 1]])
    #expect(PrintColumnWidths.bands(Array(repeating: 100, count: 7), enough: 60, in: 300) == [Array(0..<7)])
    #expect(PrintColumnWidths.bands(Array(repeating: 20, count: 20), enough: 60, in: 300) == [Array(0..<20)])
    #expect(PrintColumnWidths.bands(Array(repeating: 100, count: 10), enough: 60, in: 300) == [Array(0..<7), [0, 7, 8, 9]])
    #expect(PrintColumnWidths.bands([100, 100, 100], enough: 60, in: 10) == [[0, 1], [0, 2]])
    #expect(PrintColumnWidths.bands([], enough: 60, in: 300) == [[]])
  }
}
