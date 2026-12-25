import CoreGraphics
import FolioCore
import Foundation
import OSLog
import ShadowAppShell
import ShadowCore
import ShadowSync

nonisolated enum PDFError: ShadowError, Equatable {
  case unwritable

  var code: String { "folio.transfer.pdf_unwritable" }
  var errorDescription: String? { "The PDF could not be written." }
}

/// Makes a PDF of a print document: cuts it into sheets, then draws one after another into the file, so that its length is no matter to the memory.
nonisolated struct PDFRenderer: Sendable {
  var setup = SheetSetup()
  var hasContents = true
  let words: PrintWords
  var locale = Locale.current

  /// Returns how many sheets there are. After an error or a cancellation nothing is left at the address.
  @concurrent
  @discardableResult
  func render(_ document: PrintDocument, pictures: [BlobID: URL], to url: URL, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> Int {
    let typesetter = PrintTypesetter(language: document.language)
    let composer = PrintComposer(
      size: setup.content.size, language: document.language, measure: typesetter, pictures: PrintPictureBook.sizes(of: pictures), words: words, locale: locale)
    let printed = try PrintLayout.sheets(of: document, hasContents: hasContents, composer: composer) { progress($0 * 0.4) }
    let symbols = await PrintSymbol.drawn(PrintSymbol.used(in: printed.sheets))
    do {
      try draw(printed, of: document, typesetter, PrintPictureBook(pictures, sheets: printed.sheets), symbols, to: url) { progress(0.4 + $0 * 0.6) }
    } catch {
      try? FileManager.default.removeItem(at: url)
      throw error
    }
    addOutline(of: document, printed, to: url)
    return printed.sheets.count
  }

  private func draw(
    _ printed: PrintedSheets, of document: PrintDocument, _ typesetter: PrintTypesetter, _ pictures: PrintPictureBook, _ symbols: [PrintSymbol: CGImage], to url: URL,
    progress: (Double) -> Void
  ) throws {
    var paper = CGRect(origin: .zero, size: setup.size)
    let facts: [CFString: Any] = [kCGPDFContextTitle: document.title, kCGPDFContextCreator: "Shadow Folio"]
    guard let context = CGContext(url as CFURL, mediaBox: &paper, facts as CFDictionary) else { throw PDFError.unwritable }
    let painter = SheetPainter(
      context: context, setup: setup, typesetter: typesetter, pictures: pictures, symbols: symbols, places: printed.places, locale: locale)
    for (index, marks) in printed.sheets.enumerated() {
      guard !Task.isCancelled else {
        context.closePDF()
        throw CancellationError()
      }
      autoreleasepool { painter.paint(marks, sheet: index) }
      progress(Double(index + 1) / Double(printed.sheets.count))
    }
    context.closePDF()
    // Drawing never says that a disk is full, so the file is looked at.
    guard CGPDFDocument(url as CFURL)?.numberOfPages == printed.sheets.count else { throw PDFError.unwritable }
  }

  /// The core writes it, since PDFKit finds none in a file that was given one with `CGPDFContextSetOutline`. A PDF without an outline is still the PDF that was asked for,
  /// so a failure is only logged.
  private func addOutline(of document: PrintDocument, _ printed: PrintedSheets, to url: URL) {
    let entries = PrintOutline.tree(document.contents).map { $0.entry(printed.places, on: setup) }
    let count = printed.sheets.count
    do {
      try PDFOutlineAppender.append(entries, to: url) { CGPDFDocument($0 as CFURL)?.numberOfPages == count }
    } catch {
      Logger(subsystem: AppIdentity.folio.id, category: "transfer").error("The PDF got no outline code=\(error.code, privacy: .public)")
    }
  }
}
