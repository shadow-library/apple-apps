import CoreGraphics
import FolioCore

/// A document cut into sheets, ready to be drawn.
nonisolated struct PrintedSheets: Sendable {
  struct Place: Hashable, Sendable {
    /// From 0.
    let sheet: Int
    let y: CGFloat
  }

  var sheets: [[SheetMark]] = []
  private(set) var places: [PrintPlace: Place] = [:]

  /// The first sheet a place is on counts.
  fileprivate mutating func add(_ marks: [SheetMark]) {
    for mark in marks { if case .place(let place) = mark.shape, places[place] == nil { places[place] = Place(sheet: sheets.count, y: mark.frame.minY) } }
    sheets.append(marks)
  }
}

/// Which words stand on which sheet. It draws nothing and knows no fonts.
nonisolated enum PrintLayout {
  /// More headings than this make a table of contents nobody reads; then only the pages are in it.
  static let maximumHeadings = 400

  static func sheets(
    of document: PrintDocument, hasContents: Bool, composer: PrintComposer, progress: (Double) -> Void = { _ in }
  ) throws(CancellationError) -> PrintedSheets {
    var made = PrintedSheets()
    if hasContents, !document.contents.isEmpty {
      add(composer.contents(title: document.title, entries: entries(of: document)), title: nil, to: &made, composer)
    }
    for (index, page) in document.pages.enumerated() {
      let stack = composer.page(page)
      guard !Task.isCancelled else { throw CancellationError() }
      add(stack, title: page.title, to: &made, composer)
      progress(Double(index + 1) / Double(document.pages.count))
    }
    return made
  }

  static func entries(of document: PrintDocument) -> [PrintEntry] {
    guard document.contents.count > maximumHeadings, document.pages.count > 1 else { return document.contents }
    return document.contents.filter(\.isPage)
  }

  private static func add(_ stack: StackPiece, title: String?, to made: inout PrintedSheets, _ composer: PrintComposer) {
    for (index, marks) in cut(stack, into: composer.size.height).enumerated() {
      let footer = composer.footer(number: made.sheets.count + 1, title: index == 0 ? nil : title)
      made.add(marks + footer)
    }
  }

  static func cut(_ piece: any PrintPiece, into height: CGFloat) -> [[SheetMark]] {
    var sheets: [[SheetMark]] = []
    var rest: (any PrintPiece)? = piece
    while let piece = rest {
      guard let part = piece.cut(SheetCut(room: height, isForced: true, whole: height * 0.3)) else { break }
      sheets.append(part.marks)
      rest = part.rest
    }
    return sheets.isEmpty ? [[]] : sheets
  }
}
