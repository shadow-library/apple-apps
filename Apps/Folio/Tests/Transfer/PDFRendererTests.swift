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

  @Test("should hold its words, its title and the paper chosen")
  func shouldHoldWords() async throws {
    let (file, _) = try await made(PrintBench.sample, in: try TransferBench(), setup: SheetSetup(paper: .letter, isLandscape: true))
    let words = try #require(file.string)
    for word in ["Plan", "Beginning", "Inside", "let value = 1", "Contents"] { #expect(words.contains(word), "\(word)") }
    #expect(file.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String == "Plan")
    #expect(file.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 792, height: 612))
  }

  @Test("should have an outline whose entries lead to the sheet with their words")
  func shouldHaveAnOutline() async throws {
    let filler = (1...60).map { "Paragraph \($0) of the first part." }.joined(separator: "\n\n")
    let (file, document) = try await made("# Alpha\n\n\(filler)\n\n# Omega\n\nThe end.", inside: ["Appendix"], in: try TransferBench())
    var entries: [PDFOutline] = []
    func gather(_ outline: PDFOutline) {
      for index in 0..<outline.numberOfChildren {
        guard let child = outline.child(at: index) else { continue }
        entries.append(child)
        gather(child)
      }
    }
    gather(try #require(file.outlineRoot))
    #expect(entries.compactMap(\.label) == document.contents.map(\.title))
    for entry in entries {
      let page = try #require(entry.destination?.page)
      let label = try #require(entry.label)
      #expect(page.string?.contains(label) == true)
      #expect(file.index(for: page) > 0)
    }
  }

  @Test("should have links to the web and to its own sheets")
  func shouldHaveLinks() async throws {
    let (file, document) = try await made(PrintBench.sample, in: try TransferBench())
    let links = (0..<file.pageCount).compactMap { file.page(at: $0) }.flatMap(\.annotations)
    #expect(links.contains { $0.url?.absoluteString == "https://example.com" })
    #expect(links.filter { $0.type == "Link" && $0.url == nil }.count == document.contents.count)
  }
}
