import Foundation

@testable import FolioCore

/// A PDF of three sheets, written by hand. The sheets are the objects 7, 5 and 6 in reading order, in two groups.
enum SmallPDF {
  static let catalog = "/Lang (en\\)\u{E9}\u{FF}) /MarkInfo << /Marked true >> /Names << /Dests << /Names [(there) [6 0 R /XYZ 0 90 0]] >> >>"

  static func file(catalog: String = catalog, trailer: String = "", lineBreak: String = "\n") -> Data {
    let objects = [
      "<< /Type /Catalog /Pages 2 0 R \(catalog) >>",
      "<< /Type /Pages /Count 3 /MediaBox [0 0 200 100] /Kids [ 3 0 R\(lineBreak)4 0 R ] >>",
      "<< /Type /Pages /Parent 2 0 R /Count 2 /Kids [ 7 0 R\(lineBreak)5 0 R ] >>",
      "<< /Type /Pages /Parent 2 0 R /Count 1 /Kids [ 6 0 R ] >>",
      "<< /Type /Page /Parent 3 0 R /Resources << >> >>",
      "<< /Type /Page /Parent 4 0 R /Resources << >> >>",
      "<< /Type /Page /Parent 3 0 R /Resources << >> >>",
    ]
    var text = "%PDF-1.3\(lineBreak)%\u{C4}\u{E5}\u{F2}\u{E5}\(lineBreak)"
    var table = "xref\(lineBreak)0 \(objects.count + 1)\(lineBreak)0000000000 65535 f \n"
    for (index, object) in objects.enumerated() {
      let offset = String(text.unicodeScalars.count)
      table += "\(String(repeating: "0", count: 10 - offset.count))\(offset) 00000 n \n"
      text += "\(index + 1) 0 obj\(lineBreak)\(object)\(lineBreak)endobj\(lineBreak)"
    }
    let start = text.unicodeScalars.count
    let lines = [table + "trailer", "<< /Size \(objects.count + 1) /Root 1 0 R \(trailer) >>", "startxref", String(start), "%%EOF", ""]
    return bytes(text + lines.joined(separator: lineBreak))
  }

  /// One byte for each character.
  static func bytes(_ text: String) -> Data { Data(text.unicodeScalars.map { UInt8(truncatingIfNeeded: $0.value) }) }
}

/// The outline of a file as a reader walks through it.
struct WalkedOutline {
  struct Line: Equatable {
    let title: String
    let depth: Int
    let target: String?
    /// Whether it names the line it is under.
    let knowsParent: Bool
  }

  private(set) var lines: [Line] = []

  /// Backwards from the last entry instead of forwards from the first.
  init(of data: Data, backwards: Bool = false) throws {
    let file = try PDFFile(data)
    guard let root = try file.catalog()["Outlines"].flatMap(PDFScanner.reference) else { return }
    try walk(file, root, 0, backwards ? ("Last", "Prev") : ("First", "Next"))
  }

  private mutating func walk(_ file: PDFFile, _ parent: PDFReference, _ depth: Int, _ way: (first: String, next: String)) throws {
    var next = try file.members(of: parent)[way.first].flatMap(PDFScanner.reference)
    while let entry = next {
      let members = try file.members(of: entry)
      lines.append(Line(title: Self.title(members["Title"] ?? ""), depth: depth, target: members["Dest"], knowsParent: members["Parent"] == "\(parent)"))
      try walk(file, entry, depth + 1, way)
      next = members[way.next].flatMap(PDFScanner.reference)
    }
  }

  /// `<FEFF0041>` is A.
  private static func title(_ written: String) -> String {
    let digits = Array(written.dropFirst(5).dropLast())
    return String(decoding: stride(from: 0, to: digits.count, by: 4).compactMap { UInt16(String(digits[$0..<min($0 + 4, digits.count)]), radix: 16) }, as: UTF16.self)
  }
}
