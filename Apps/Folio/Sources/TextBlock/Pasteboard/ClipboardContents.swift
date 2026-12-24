import FolioCore
import Foundation

/// What is on the pasteboard, already taken off it, so that reading it can happen anywhere.
nonisolated struct ClipboardContents: Sendable {
  struct Picture: Sendable {
    let data: Data
    let type: String
  }

  var items = PasteboardItems()
  var files: [URL] = []
  var provided: ProvidedFiles?
  var picture: Picture?

  static let markdownType = "net.daringfireball.markdown"
  /// The best form first.
  static let pictureTypes = ["public.png", "public.jpeg", "public.heic", "com.compuserve.gif", "org.webmproject.webp", "public.tiff"]

  var isEmpty: Bool {
    files.isEmpty && provided == nil && picture == nil && [items.text, items.url, items.markdown].allSatisfy { $0?.isEmpty != false } && items.html == nil
      && items.blocks == nil
  }

  /// Reading this much takes a moment that a key press can wait for.
  var isSmall: Bool { (items.html?.count ?? 0) + (items.blocks?.count ?? 0) + (items.text?.utf8.count ?? 0) < 64 * 1024 }

  /// The form that says most to a text with this role. Nil when there is nothing it can take.
  func content(for role: BlockTextStyle.Role, overWords: Bool, isPlain: Bool) throws(FolioError) -> PastedContent? {
    let words = items.text ?? items.markdown ?? items.url ?? ""
    if role == .code || isPlain { return words.isEmpty ? nil : .plain(words) }
    if !files.isEmpty { return .files(files) }
    if let provided { return .provided(provided) }
    if let picture, items.blocks == nil, items.text?.contains(where: { !$0.isWhitespace }) != true { return .image(picture.data, type: picture.type) }
    guard let read = try PasteboardReader.read(items) else { return nil }
    if overWords, let url = read.link.flatMap(LinkOpening.url) { return .url(url) }
    switch read.source {
    // Words without a style take that of the words around them.
    case .text, .grid: if !words.contains(where: \.isNewline) || role.isField { return .plain(words) }
    default: if role.isField, read.grid != nil, words.contains("\t") { return .plain(words) }
    }
    return .blocks(read.branches)
  }
}

nonisolated extension BlockTextStyle.Role {
  /// A place for a few words, which no block can go into.
  var isField: Bool {
    switch self {
    case .caption, .cell, .headerCell: true
    case .body, .heading, .quote, .code: false
    }
  }
}

/// Selected words in every form another program can read, the app's own with everything in it.
nonisolated struct ClipboardWords {
  let blocks: Data
  let html: String
  let plain: String

  init(_ text: RichText) {
    blocks = BlockClipboard.data(text)
    html = HTMLWriter.fragment([BlockBranch(Block(.paragraph, text))])
    plain = PlainTextWriter.text(of: text)
  }
}
