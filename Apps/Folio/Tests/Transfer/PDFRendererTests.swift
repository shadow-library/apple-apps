import CoreGraphics
import FolioCore
import Foundation
import PDFKit
import Testing

@testable import Folio

/// The file as the system reads it back, so these need its own PDF drawing.
@Suite("The finished PDF", TestTimeLimit.standard, .enabled(if: NSClassFromString("PDFDocument") != nil))
@MainActor
struct PDFRendererTests {
  private func made(_ markdown: String, inside: [String] = [], in bench: TransferBench, setup: SheetSetup = SheetSetup()) async throws -> (PDFDocument, PrintDocument) {
    let workspace = try bench.workspace("Notes")
    let page = try await PageWrites(workspace).createPage(PageDraft(title: "Plan", icon: .emoji("🌱"), blocks: try MarkdownReader.read(markdown).branches)).page
    for title in inside { _ = try await bench.page(title, in: workspace, .page(page)) }
    let document = try await ExportJob.exporter(workspace, locale: Locale(identifier: "en_US")).printDocument(.pages([page], withSubpages: true))
    let url = bench.root.file("Plan.pdf")
    let count = try await PDFRenderer(setup: setup, words: PrintBench.words, locale: Locale(identifier: "en_US")).render(document, pictures: [:], to: url)
    let file = try #require(PDFDocument(url: url))
    #expect(file.pageCount == count)
    return (file, document)
  }

  private struct Difference: Error {
    let found: String
    let expected: String
  }

  /// The log of the apps' tests shows an error in full and of an expectation only its source.
  private func compare<Value: Equatable>(_ found: Value, _ expected: Value) throws {
    guard found != expected else { return }
    throw Difference(found: "\(found)", expected: "\(expected)")
  }

  @Test("should hold its words, its title and the paper chosen")
  func shouldHoldWords() async throws {
    let (file, _) = try await made(PrintBench.sample, in: try TransferBench(), setup: SheetSetup(paper: .letter, isLandscape: true))
    let words = try #require(file.string)
    for word in ["Plan", "Beginning", "Inside", "let value = 1", "Contents"] { #expect(words.contains(word), "\(word)") }
    #expect(file.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String == "Plan")
    #expect(file.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 792, height: 612))
  }

  /// Two headings on sheets of their own and a page inside, with a table of contents before them.
  private func longPlan() async throws -> (PDFDocument, PrintDocument) {
    let filler = (1...60).map { "Paragraph \($0) of the first part." }.joined(separator: "\n\n")
    return try await made("# Alpha\n\n\(filler)\n\n# Omega\n\nThe end.", inside: ["Appendix"], in: try TransferBench())
  }

  /// Each entry before those inside it.
  private func entries(of file: PDFDocument) -> [PDFOutline] {
    func inside(_ outline: PDFOutline) -> [PDFOutline] { (0..<outline.numberOfChildren).compactMap { outline.child(at: $0) }.flatMap { [$0] + inside($0) } }
    return file.outlineRoot.map(inside) ?? []
  }

  @Test("should have an outline")
  func shouldHaveAnOutline() async throws {
    let (file, _) = try await longPlan()
    #expect(file.outlineRoot != nil)
  }

  @Test("should name every page and heading in its outline, in order")
  func shouldNameWhatIsInTheOutline() async throws {
    let (file, document) = try await longPlan()
    try compare(entries(of: file).compactMap(\.label), document.contents.map(\.title))
  }

  @Test("should lead each entry of its outline to the first sheet after the contents with its words")
  func shouldLeadToTheSheetsOfTheOutline() async throws {
    let (file, document) = try await longPlan()
    let sheets = document.contents.map { entry in (1..<file.pageCount).first { file.page(at: $0)?.string?.contains(entry.title) == true } }
    try compare(entries(of: file).map { $0.destination?.page.map(file.index(for:)) }, sheets)
  }

  @Test("should have links to the web and to its own sheets")
  func shouldHaveLinks() async throws {
    let (file, document) = try await made(PrintBench.sample, in: try TransferBench())
    let links = (0..<file.pageCount).compactMap { file.page(at: $0) }.flatMap(\.annotations)
    #expect(links.contains { $0.url?.absoluteString == "https://example.com" })
    #expect(links.filter { $0.type == "Link" && $0.url == nil }.count == document.contents.count)
  }

  @Test("should lead every link within it to a sheet")
  func shouldLeadLinksToSheets() async throws {
    let (file, document) = try await made(PrintBench.sample, in: try TransferBench())
    let links = (0..<file.pageCount).compactMap { file.page(at: $0) }.flatMap(\.annotations).filter { $0.type == "Link" && $0.url == nil }
    let ways = links.map { link -> String in
      if ((link.action as? PDFActionGoTo)?.destination.page ?? link.destination?.page) != nil { return "sheet" }
      return "\(link.action.map { "\(type(of: $0))" } ?? "no action"), \(link.destination == nil ? "no destination" : "a destination without a sheet")"
    }
    try compare(ways, document.contents.map { _ in "sheet" })
  }
}
