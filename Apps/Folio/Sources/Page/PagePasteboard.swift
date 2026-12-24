import FolioCore
import Foundation

#if os(macOS)
  import AppKit
#else
  import UIKit
  import UniformTypeIdentifiers
#endif

/// Puts words on the pasteboard, with the same as blocks for this app and as HTML for others.
enum PagePasteboard {
  static func copy(text: String, html: String? = nil, blocks: Data) {
    #if os(macOS)
      let pasteboard = NSPasteboard.general
      pasteboard.clearContents()
      pasteboard.setString(text, forType: .string)
      if let html { pasteboard.setString(html, forType: .html) }
      pasteboard.setData(blocks, forType: NSPasteboard.PasteboardType(BlockClipboard.format))
    #else
      var item: [String: Any] = [UTType.utf8PlainText.identifier: text, BlockClipboard.format: blocks]
      if let html { item[UTType.html.identifier] = Data(html.utf8) }
      UIPasteboard.general.setItems([item])
    #endif
  }
}
