import FolioCore
import Foundation
import UniformTypeIdentifiers

#if canImport(UIKit)
  import UIKit

  @MainActor
  enum SystemPasteboard {
    static var canPaste: Bool {
      let board = UIPasteboard.general
      return board.hasStrings || board.hasURLs || board.hasImages || board.contains(pasteboardTypes: [BlockClipboard.format, UTType.html.identifier]) || board.offersFile
    }

    static func write(_ words: ClipboardWords) {
      UIPasteboard.general.setItems([
        [BlockClipboard.format: words.blocks, UTType.html.identifier: Data(words.html.utf8), UTType.utf8PlainText.identifier: words.plain]
      ])
    }

    static func write(_ url: URL) { UIPasteboard.general.setItems([[UTType.url.identifier: url, UTType.utf8PlainText.identifier: url.absoluteString]]) }

    static func read() -> ClipboardContents {
      let board = UIPasteboard.general
      var contents = ClipboardContents()
      contents.items.blocks = board.data(forPasteboardType: BlockClipboard.format)
      contents.items.html = board.data(forPasteboardType: UTType.html.identifier) ?? board.data(forPasteboardType: UTType.rtf.identifier).flatMap(RichTextFormat.html)
      contents.items.markdown = board.data(forPasteboardType: ClipboardContents.markdownType).flatMap { String(bytes: $0, encoding: .utf8) }
      contents.items.text = board.hasStrings ? board.string : nil
      if board.hasURLs, let url = board.url, !url.isFileURL { contents.items.url = url.absoluteString }
      if contents.items.blocks == nil { contents.provided = board.providedFiles }
      if contents.provided == nil, board.hasImages {
        contents.picture =
          ClipboardContents.pictureTypes.lazy.compactMap { type in board.data(forPasteboardType: type).map { ClipboardContents.Picture(data: $0, type: type) } }.first
      }
      return contents
    }
  }

  extension UIPasteboard {
    /// Files another app copied, which come by what is in them. A single picture is on the clipboard itself, and with words beside it a file is only another form of them.
    var providedFiles: ProvidedFiles? {
      let providers = itemProviders
      guard url?.isFileURL == true || (!hasStrings && (providers.count > 1 || !hasImages)) else { return nil }
      return ProvidedFiles(providers.compactMap(ProvidedFile.source(of:)))
    }

    /// Whether Paste has a file to offer. Only the types are asked for, since reading more needs the owner's leave.
    var offersFile: Bool { ProvidedFile.part(among: types.compactMap { UTType($0) }) != nil }
  }
#else
  import AppKit

  @MainActor
  enum SystemPasteboard {
    static let blocks = NSPasteboard.PasteboardType(BlockClipboard.format)

    static var canPaste: Bool {
      let types = NSPasteboard.general.types ?? []
      return types.contains { [blocks, .string, .html, .URL, .fileURL].contains($0) || ClipboardContents.pictureTypes.contains($0.rawValue) }
    }

    static func write(_ words: ClipboardWords) {
      let item = NSPasteboardItem()
      item.setData(words.blocks, forType: blocks)
      item.setString(words.html, forType: .html)
      item.setString(words.plain, forType: .string)
      write(item)
    }

    static func write(_ url: URL) {
      let item = NSPasteboardItem()
      item.setString(url.absoluteString, forType: .URL)
      item.setString(url.absoluteString, forType: .string)
      write(item)
    }

    static func read() -> ClipboardContents {
      let board = NSPasteboard.general
      var contents = ClipboardContents()
      contents.items.blocks = board.data(forType: blocks)
      contents.items.html = board.data(forType: .html) ?? board.data(forType: .rtf).flatMap(RichTextFormat.html)
      contents.items.markdown = board.string(forType: NSPasteboard.PasteboardType(ClipboardContents.markdownType))
      contents.items.text = board.string(forType: .string)
      contents.items.url = board.string(forType: .URL)
      contents.items.urlTitle = board.string(forType: NSPasteboard.PasteboardType("public.url-name"))
      contents.files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
      contents.picture =
        ClipboardContents.pictureTypes.lazy.compactMap { type in
          board.data(forType: NSPasteboard.PasteboardType(type)).map { ClipboardContents.Picture(data: $0, type: type) }
        }.first
      return contents
    }

    private static func write(_ item: NSPasteboardItem) {
      let board = NSPasteboard.general
      board.clearContents()
      board.writeObjects([item])
    }
  }
#endif

/// Notes and some word processors copy their styles only as RTF, which the system can turn into HTML.
@MainActor
enum RichTextFormat {
  static let limit = 1024 * 1024

  static func html(_ data: Data) -> Data? {
    guard data.count <= limit, let text = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil) else {
      return nil
    }
    return try? text.data(from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.html])
  }
}
