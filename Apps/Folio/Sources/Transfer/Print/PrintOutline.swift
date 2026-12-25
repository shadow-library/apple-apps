import CoreGraphics
import FolioCore

/// The pages and headings that a reader shows beside a PDF.
nonisolated struct PrintOutline: Hashable, Sendable {
  let title: String
  let place: PrintPlace
  var children: [PrintOutline] = []

  static func tree(_ entries: [PrintEntry]) -> [PrintOutline] {
    var rest = entries[...]
    return branches(&rest, above: -1)
  }

  private static func branches(_ rest: inout ArraySlice<PrintEntry>, above depth: Int) -> [PrintOutline] {
    var found: [PrintOutline] = []
    while let entry = rest.first, entry.depth > depth {
      rest.removeFirst()
      found.append(PrintOutline(title: entry.title, place: entry.place, children: branches(&rest, above: entry.depth)))
    }
    return found
  }

  /// As it goes into the file. What stands on no sheet is listed and leads nowhere.
  func entry(_ places: [PrintPlace: PrintedSheets.Place], on setup: SheetSetup) -> PDFOutlineEntry {
    let found = places[place]
    return PDFOutlineEntry(
      title: title, sheet: found?.sheet, top: found.map { Int(setup.top(of: $0.y).rounded(.up)) } ?? 0, children: children.map { $0.entry(places, on: setup) })
  }
}
