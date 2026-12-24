import CoreGraphics
import FolioCore
import Foundation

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

  /// As the system takes it: sheets count from 1.
  func dictionary(_ places: [PrintPlace: PrintedSheets.Place]) -> [CFString: Any] {
    var members: [CFString: Any] = [kCGPDFOutlineTitle: title]
    if let place = places[place] { members[kCGPDFOutlineDestination] = place.sheet + 1 }
    if !children.isEmpty { members[kCGPDFOutlineChildren] = children.map { $0.dictionary(places) } }
    return members
  }
}
