import FolioCore
import Foundation

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

/// Tables going to the clipboard and coming from it.
enum DatabaseClipboard {
  /// The last cells copied in this app and the text that stood for them.
  private static var copied: (text: String, cells: [[GridCell]])?
  private static let posix = Locale(identifier: "en_US_POSIX")

  /// Values as other apps and this one read them, whatever the device's language.
  static func words(_ lookup: DatabaseLookup) -> ValueText { ValueText(lookup, form: .data, locale: posix) }

  static func copy(_ cells: [[GridCell]]) {
    let text = text(for: cells)
    #if os(macOS)
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(text, forType: .string)
    #else
      UIPasteboard.general.string = text
    #endif
  }

  /// The text of cells that the system itself puts on the clipboard.
  static func text(for cells: [[GridCell]]) -> String {
    let text = ClipboardGrid.text(of: cells.map { $0.map(\.text) })
    copied = (text, cells)
    return text
  }

  /// What there is to paste, with the language its words are in.
  static var table: (cells: [[GridCell]], locale: Locale)? {
    #if os(macOS)
      let text = NSPasteboard.general.string(forType: .string)
    #else
      let text = UIPasteboard.general.string
    #endif
    return text.flatMap(table)
  }

  /// Cells copied in this app come back as they were. A table from elsewhere is written the way the owner writes.
  static func table(in text: String) -> (cells: [[GridCell]], locale: Locale)? {
    if let copied, copied.text == text { return (copied.cells, posix) }
    let rows = ClipboardGrid.rows(in: text)
    return rows.isEmpty ? nil : (rows.map { row in row.map { GridCell($0) } }, .autoupdatingCurrent)
  }
}
