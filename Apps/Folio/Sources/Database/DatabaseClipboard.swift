import FolioCore
import Foundation

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

/// Tables going to the clipboard and coming from it.
enum DatabaseClipboard {
  /// What a look at the clipboard brought.
  enum Contents: Equatable {
    case table(cells: [[GridCell]], locale: Locale)
    /// It holds text, and the app was given none.
    case refused
    case nothing
  }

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
    guard case .table(let cells, let locale) = contents else { return nil }
    return (cells, locale)
  }

  /// Reading what another app copied makes an iPhone or an iPad ask the owner, who can say no.
  static var contents: Contents {
    #if os(macOS)
      contents(of: NSPasteboard.general.string(forType: .string), holdsText: false)
    #else
      contents(of: UIPasteboard.general.string, holdsText: UIPasteboard.general.hasStrings)
    #endif
  }

  static func contents(of text: String?, holdsText: Bool) -> Contents {
    guard let text else { return holdsText ? .refused : .nothing }
    return table(in: text).map { .table(cells: $0.cells, locale: $0.locale) } ?? .nothing
  }

  /// Cells copied in this app come back as they were. A table from elsewhere is written the way the owner writes.
  static func table(in text: String) -> (cells: [[GridCell]], locale: Locale)? {
    if let copied, copied.text == text { return (copied.cells, posix) }
    let rows = ClipboardGrid.rows(in: text)
    return rows.isEmpty ? nil : (rows.map { row in row.map { GridCell($0) } }, .autoupdatingCurrent)
  }
}
