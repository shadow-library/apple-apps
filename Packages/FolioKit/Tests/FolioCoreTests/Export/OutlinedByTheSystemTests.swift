#if canImport(CoreGraphics)
  import CoreGraphics
  import Foundation
  import Testing

  @testable import FolioCore

  /// Only the system can say how it ends the files it draws, and whether it reads them with what was added.
  @Suite("A PDF of the system that gets an outline", TestTimeLimit.quick)
  struct OutlinedByTheSystemTests {
    private let folder: ArchiveFolder
    private let url: URL
    /// How the file ended before anything was added, for the log.
    private let end: Comment

    /// Draws what a PDF of the app is made of: tagged sheets, a named place and a link to it.
    init() throws {
      folder = try ArchiveFolder()
      url = folder.file("Drawn.pdf")
      var paper = CGRect(x: 0, y: 0, width: 300, height: 400)
      let context = try #require(CGContext(url as CFURL, mediaBox: &paper, [kCGPDFContextTitle: "Plan"] as CFDictionary))
      for sheet in 0..<3 {
        context.beginPDFPage(nil)
        CGPDFContextBeginTag(context, .header1, [CGPDFTagProperty.languageText.rawValue: "en"] as CFDictionary)
        context.fill(CGRect(x: 20, y: 300, width: 100, height: 20))
        CGPDFContextEndTag(context)
        if sheet == 0 { context.setDestination("there" as CFString, for: CGRect(x: 20, y: 300, width: 100, height: 20)) }
        if sheet == 2 { context.addDestination("there" as CFString, at: CGPoint(x: 0, y: 328)) }
        context.endPDFPage()
      }
      context.closePDF()
      end = "It ended with: \(String(decoding: try Data(contentsOf: url).suffix(800), as: UTF8.self))"
    }

    private func addOutline() throws { try PDFOutlineAppender.append([PDFOutlineEntry(title: "Omega", sheet: 2, top: 328)], to: url) { _ in true } }

    @Test("should be read up to its catalog and its sheets")
    func shouldBeRead() throws {
      #expect(throws: Never.self, end) { try addOutline() }
    }

    @Test("should have an outline for the system")
    func shouldHaveAnOutline() throws {
      try addOutline()
      #expect(CGPDFDocument(url as CFURL)?.outline != nil, end)
    }

    @Test("should name its entry for the system")
    func shouldNameItsEntry() throws {
      try addOutline()
      let outline = CGPDFDocument(url as CFURL)?.outline.map { "\($0 as NSDictionary)" }
      #expect(outline?.contains("Omega") == true, "\(outline ?? "none"). \(end)")
    }

    @Test("should have its sheets as before")
    func shouldKeepItsSheets() throws {
      try addOutline()
      #expect(CGPDFDocument(url as CFURL)?.numberOfPages == 3, end)
    }
  }
#endif
