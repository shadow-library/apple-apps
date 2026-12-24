import Foundation

/// What a file is to an import.
enum FileKind: Hashable, Sendable {
  case markdown
  case html
  case text
  case table
  /// Our own record beside an export.
  case sidecar
  /// Part of how a website looks, not of what it says.
  case support
  case archive
  case attachment(type: String)

  /// Whether the file becomes a page.
  var isPage: Bool { self == .markdown || self == .html || self == .text }
  var isAttachment: Bool { if case .attachment = self { true } else { self == .archive } }

  private static let supports: Set<String> = ["css", "js", "mjs", "map", "woff", "woff2", "ttf", "otf", "eot", "webmanifest"]

  /// Nil for a name that says nothing, whose content then has to.
  init?(name: String) {
    let suffix = FileType.suffix(of: name)
    guard !suffix.isEmpty else { return nil }
    switch suffix {
    case "md", "markdown", "mdown", "mkd": self = .markdown
    case "html", "htm", "xhtml": self = .html
    case "txt", "text": self = .text
    case "csv", "tsv": self = .table
    case "zip": self = .archive
    case "json" where name == ExportSidecar.fileName: self = .sidecar
    default: self = Self.supports.contains(suffix) ? .support : .attachment(type: FileType.identifier(ofSuffix: suffix) ?? FileType.data)
    }
  }

  /// Looks into a file whose name says nothing.
  init(content: Data) {
    if let type = FileType.identifier(ofContent: content) {
      self = type == "public.zip-archive" ? .archive : .attachment(type: type)
    } else if Self.looksLikeHTML(content) {
      self = .html
    } else if !content.isEmpty, !content.contains(0), String(data: content, encoding: .utf8) != nil {
      self = .text
    } else {
      self = .attachment(type: FileType.data)
    }
  }

  static func looksLikeHTML(_ content: Data) -> Bool {
    let head = String(decoding: content.prefix(512), as: UTF8.self).drop { $0.isWhitespace || $0 == "\u{FEFF}" }.lowercased()
    return head.hasPrefix("<!doctype html") || head.hasPrefix("<html") || (head.hasPrefix("<?xml") && head.contains("<html"))
  }
}

/// Uniform type identifiers by file extension and by the first bytes, since the system's own list exists only on Apple's platforms.
enum FileType {
  static let data = "public.data"

  private static let identifiers: [String: String] = [
    "png": "public.png", "jpg": "public.jpeg", "jpeg": "public.jpeg", "jpe": "public.jpeg", "gif": "com.compuserve.gif", "heic": "public.heic", "heif": "public.heif",
    "webp": "org.webmproject.webp", "tif": "public.tiff", "tiff": "public.tiff", "bmp": "com.microsoft.bmp", "svg": "public.svg-image", "avif": "public.avif",
    "ico": "com.microsoft.ico", "pdf": "com.adobe.pdf", "mp4": "public.mpeg-4", "m4v": "com.apple.m4v-video", "mov": "com.apple.quicktime-movie", "avi": "public.avi",
    "mpg": "public.mpeg", "mpeg": "public.mpeg", "mkv": "org.matroska.mkv", "webm": "org.webmproject.webm", "mp3": "public.mp3", "m4a": "com.apple.m4a-audio",
    "wav": "com.microsoft.waveform-audio", "aac": "public.aac-audio", "aif": "public.aiff-audio", "aiff": "public.aiff-audio", "flac": "org.xiph.flac",
    "ogg": "org.xiph.ogg-audio", "zip": "public.zip-archive", "gz": "org.gnu.gnu-zip-archive", "tar": "public.tar-archive", "7z": "org.7-zip.7-zip-archive",
    "docx": "org.openxmlformats.wordprocessingml.document", "xlsx": "org.openxmlformats.spreadsheetml.sheet",
    "pptx": "org.openxmlformats.presentationml.presentation", "doc": "com.microsoft.word.doc", "xls": "com.microsoft.excel.xls", "ppt": "com.microsoft.powerpoint.ppt",
    "rtf": "public.rtf", "rtfd": "com.apple.rtfd", "odt": "org.oasis-open.opendocument.text", "pages": "com.apple.iwork.pages.sffpages",
    "numbers": "com.apple.iwork.numbers.sffnumbers", "key": "com.apple.iwork.keynote.sffkey", "epub": "org.idpf.epub-container", "json": "public.json",
    "xml": "public.xml", "yaml": "public.yaml", "yml": "public.yaml", "txt": "public.plain-text", "md": "net.daringfireball.markdown", "csv": "public.comma-separated-values-text",
    "tsv": "public.tab-separated-values-text", "html": "public.html", "htm": "public.html", "ics": "com.apple.ical.ics", "vcf": "public.vcard", "eml": "com.apple.mail.email",
    "css": "public.css", "js": "com.netscape.javascript-source", "py": "public.python-script", "swift": "public.swift-source", "sh": "public.shell-script",
    "ttf": "public.truetype-ttf-font", "otf": "public.opentype-font", "psd": "com.adobe.photoshop-image", "ai": "com.adobe.illustrator.ai-image",
  ]

  /// What stands after the last dot, in lowercase. A name that only begins with a dot has none, and the number in `Notes v1.2` is none either.
  static func suffix(of name: String) -> String {
    guard let dot = name.lastIndex(of: "."), dot > name.startIndex else { return "" }
    let suffix = name[name.index(after: dot)...]
    guard suffix.utf8.count <= 12, suffix.utf8.allSatisfy(MarkupByte.isAlphanumeric), suffix.utf8.contains(where: { !MarkupByte.isDigit($0) }) else { return "" }
    return suffix.lowercased()
  }

  static func stem(of name: String) -> String { suffix(of: name).isEmpty ? name : String(name[..<(name.lastIndex(of: ".") ?? name.endIndex)]) }

  static func identifier(ofSuffix suffix: String) -> String? { identifiers[suffix] }

  static func isImage(_ type: String) -> Bool {
    [
      "public.png", "public.jpeg", "com.compuserve.gif", "public.heic", "public.heif", "org.webmproject.webp", "public.tiff", "com.microsoft.bmp", "public.svg-image",
      "public.avif", "public.image",
    ].contains(type)
  }

  /// The extension for a kind of picture, for one that comes without a name.
  static func suffix(ofImage type: String) -> String {
    switch type {
    case "public.jpeg": "jpg"
    case "com.compuserve.gif": "gif"
    case "org.webmproject.webp": "webp"
    case "public.svg-image": "svg"
    case "com.microsoft.bmp": "bmp"
    case "public.tiff": "tiff"
    case "public.heic": "heic"
    default: "png"
    }
  }

  static func identifier(ofContent content: Data) -> String? {
    let head = [UInt8](content.prefix(16))
    func has(_ bytes: [UInt8], at start: Int = 0) -> Bool { head.count >= start + bytes.count && Array(head[start..<start + bytes.count]) == bytes }
    func has(_ text: String, at start: Int = 0) -> Bool { has(Array(text.utf8), at: start) }
    if has([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) { return "public.png" }
    if has([0xFF, 0xD8, 0xFF]) { return "public.jpeg" }
    if has("GIF87a") || has("GIF89a") { return "com.compuserve.gif" }
    if has("RIFF"), has("WEBP", at: 8) { return "org.webmproject.webp" }
    if has("RIFF"), has("WAVE", at: 8) { return "com.microsoft.waveform-audio" }
    if has("%PDF-") { return "com.adobe.pdf" }
    if has([0x49, 0x49, 0x2A, 0x00]) || has([0x4D, 0x4D, 0x00, 0x2A]) { return "public.tiff" }
    if has([0x50, 0x4B, 0x03, 0x04]) || has([0x50, 0x4B, 0x05, 0x06]) { return "public.zip-archive" }
    if has("ftyp", at: 4) {
      if has("heic", at: 8) || has("heix", at: 8) { return "public.heic" }
      if has("mif1", at: 8) || has("msf1", at: 8) { return "public.heif" }
      if has("avif", at: 8) { return "public.avif" }
      if has("qt  ", at: 8) { return "com.apple.quicktime-movie" }
      if has("M4A ", at: 8) { return "com.apple.m4a-audio" }
      return "public.mpeg-4"
    }
    if has("ID3") { return "public.mp3" }
    return nil
  }
}

/// A picture's size in pixels, read from the head of its file, so that a page keeps its shape while the picture loads.
enum PictureSize {
  static func read(_ content: Data) -> (width: Int, height: Int)? {
    let bytes = [UInt8](content.prefix(512 << 10))
    func big(_ at: Int) -> Int { at + 1 < bytes.count ? Int(bytes[at]) << 8 | Int(bytes[at + 1]) : 0 }
    func little(_ at: Int) -> Int { at + 1 < bytes.count ? Int(bytes[at]) | Int(bytes[at + 1]) << 8 : 0 }
    let size: (width: Int, height: Int)?
    switch FileType.identifier(ofContent: content) {
    case "public.png": size = (big(16) << 16 | big(18), big(20) << 16 | big(22))
    case "com.compuserve.gif": size = (little(6), little(8))
    case "public.jpeg": size = jpeg(bytes)
    case "org.webmproject.webp":
      switch bytes.count > 30 ? bytes[15] : 0 {
      case UInt8(ascii: "X"): size = (1 + little(24) + Int(bytes[26]) << 16, 1 + little(27) + Int(bytes[29]) << 16)
      case UInt8(ascii: "L"): size = (1 + (little(21) & 0x3FFF), 1 + ((little(22) >> 6) | (Int(bytes[24]) & 0x0F) << 10))
      case UInt8(ascii: " "): size = (little(26) & 0x3FFF, little(28) & 0x3FFF)
      default: size = nil
      }
    default: size = nil
    }
    guard let size, (1...100_000).contains(size.width), (1...100_000).contains(size.height) else { return nil }
    return size
  }

  /// The frame header gives the size as the sensor saw it; a picture that is turned by its metadata is given the other way round.
  private static func jpeg(_ bytes: [UInt8]) -> (width: Int, height: Int)? {
    var index = 2
    var isTurned = false
    while index + 9 < bytes.count {
      guard bytes[index] == 0xFF else { return nil }
      let marker = bytes[index + 1]
      if marker == 0xFF || marker == 0x01 || (0xD0...0xD9).contains(marker) {
        index += marker == 0xFF ? 1 : 2
        continue
      }
      let length = Int(bytes[index + 2]) << 8 | Int(bytes[index + 3])
      guard length >= 2 else { return nil }
      if marker == 0xE1 { isTurned = isTurned || turns(bytes[min(index + 4, bytes.count)..<min(index + 2 + length, bytes.count)]) }
      if (0xC0...0xCF).contains(marker), marker != 0xC4, marker != 0xC8, marker != 0xCC {
        let (height, width) = (Int(bytes[index + 5]) << 8 | Int(bytes[index + 6]), Int(bytes[index + 7]) << 8 | Int(bytes[index + 8]))
        return isTurned ? (height, width) : (width, height)
      }
      index += 2 + length
    }
    return nil
  }

  private static func turns(_ segment: ArraySlice<UInt8>) -> Bool {
    let bytes = Array(segment)
    guard bytes.count > 20, bytes.starts(with: Array("Exif\0\0".utf8)) else { return false }
    let tiff = Array(bytes[6...])
    let isLittle = tiff[0] == UInt8(ascii: "I")
    func number(_ at: Int, _ count: Int) -> Int {
      guard at >= 0, at + count <= tiff.count else { return 0 }
      let part = tiff[at..<at + count]
      return (isLittle ? Array(part.reversed()) : Array(part)).reduce(0) { $0 << 8 | Int($1) }
    }
    let start = number(4, 4)
    for entry in 0..<min(number(start, 2), 200) where number(start + 2 + entry * 12, 2) == 0x0112 { return (5...8).contains(number(start + 10 + entry * 12, 2)) }
    return false
  }
}
