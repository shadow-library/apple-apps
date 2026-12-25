import FolioCore
import Foundation
import UniformTypeIdentifiers

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

/// Blocks on the system's clipboard: exactly for this app, as HTML and as text for every other one.
@MainActor
enum BlockPasteboard {
  nonisolated struct Representation: Sendable {
    let type: String
    let data: Data
  }

  /// What is on the clipboard: a picture or files to keep, else words to read.
  struct Items {
    var attachment: PastedContent?
    var words = PasteboardItems()
  }

  nonisolated static func representations(of branches: [BlockBranch], titles: [PageID: String] = [:]) -> [Representation] {
    let links = MarkupLinks(page: { page, _ in titles[page].map { MarkupLink(title: $0) } })
    let html = "<meta charset=\"utf-8\">" + HTMLWriter.fragment(branches, links: links)
    return [
      Representation(type: BlockClipboard.format, data: BlockClipboard.data(branches)), Representation(type: UTType.html.identifier, data: Data(html.utf8)),
      Representation(type: UTType.utf8PlainText.identifier, data: Data(PlainTextWriter.text(of: branches).utf8)),
    ]
  }

  /// For a drag to another app; it is asked on a thread of the system's.
  nonisolated static func provider(of representations: [Representation]) -> NSItemProvider {
    let provider = NSItemProvider()
    for part in representations {
      provider.registerDataRepresentation(forTypeIdentifier: part.type, visibility: .all) { done in
        done(part.data, nil)
        return nil
      }
    }
    return provider
  }

  static func put(_ branches: [BlockBranch], titles: [PageID: String]) { write(representations(of: branches, titles: titles)) }

  static func put(_ text: RichText) {
    write([
      Representation(type: BlockClipboard.format, data: BlockClipboard.data(text)), Representation(type: UTType.utf8PlainText.identifier, data: Data(text.plain.utf8)),
    ])
  }

  static func put(code: String) { write([Representation(type: UTType.utf8PlainText.identifier, data: Data(code.utf8))]) }

  static func put(picture url: URL, type: String) async throws {
    let data = try await contents(of: url)
    write([Representation(type: type, data: data)])
  }

  @concurrent
  nonisolated static func read(_ items: PasteboardItems) async throws -> PasteboardContent? { try PasteboardReader.read(items) }

  @concurrent
  private nonisolated static func contents(of url: URL) async throws -> Data { try Data(contentsOf: url, options: .mappedIfSafe) }

  #if canImport(UIKit)
    static var hasContent: Bool {
      let board = UIPasteboard.general
      return board.hasStrings || board.hasImages || board.hasURLs || board.contains(pasteboardTypes: [BlockClipboard.format]) || board.offersFile
    }

    static func items() -> Items {
      let board = UIPasteboard.general
      var items = Items()
      items.words.blocks = board.data(forPasteboardType: BlockClipboard.format)
      if items.words.blocks == nil, let files = board.providedFiles {
        items.attachment = .provided(files)
        return items
      }
      if items.words.blocks == nil, !board.hasStrings, let picture = picture(on: board) {
        items.attachment = picture
        return items
      }
      items.words.html = board.data(forPasteboardType: UTType.html.identifier)
      items.words.text = board.string
      items.words.url = board.url?.absoluteString
      return items
    }

    private static func picture(on board: UIPasteboard) -> PastedContent? {
      for type in board.types where UTType(type)?.conforms(to: .image) == true {
        if let data = board.data(forPasteboardType: type) { return .image(data, type: type) }
      }
      return nil
    }

    private static func write(_ representations: [Representation]) {
      UIPasteboard.general.setItems([Dictionary(representations.map { ($0.type, $0.data as Any) }) { first, _ in first }])
    }
  #else
    static var hasContent: Bool { NSPasteboard.general.types?.isEmpty == false }

    static func items() -> Items { items(on: .general) }

    static func items(on board: NSPasteboard) -> Items {
      var items = Items()
      items.words.blocks = board.data(forType: NSPasteboard.PasteboardType(BlockClipboard.format))
      let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
      if items.words.blocks == nil, !files.isEmpty {
        items.attachment = .files(files)
        return items
      }
      if items.words.blocks == nil, board.string(forType: .string) == nil, let picture = picture(on: board) {
        items.attachment = picture
        return items
      }
      items.words.html = board.data(forType: .html)
      items.words.text = board.string(forType: .string)
      items.words.url = board.string(forType: .URL)
      items.words.urlTitle = board.string(forType: NSPasteboard.PasteboardType("public.url-name"))
      return items
    }

    static func picture(on board: NSPasteboard) -> PastedContent? {
      for type in board.types ?? [] where UTType(type.rawValue)?.conforms(to: .image) == true {
        if let data = board.data(forType: type) { return .image(data, type: type.rawValue) }
      }
      return nil
    }

    private static func write(_ representations: [Representation]) {
      let board = NSPasteboard.general
      board.clearContents()
      for part in representations { board.setData(part.data, forType: NSPasteboard.PasteboardType(part.type)) }
    }
  #endif
}
