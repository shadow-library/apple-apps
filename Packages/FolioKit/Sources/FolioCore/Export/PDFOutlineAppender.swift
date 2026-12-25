import Foundation

extension FolioError.Code {
  /// A PDF that cannot be followed to its sheets.
  public static let pdfDamaged: Self = "folio.pdf.damaged"
  /// Its table of objects is a compressed stream, or it is encrypted.
  public static let pdfUnsupported: Self = "folio.pdf.unsupported"
  public static let pdfSheetAbsent: Self = "folio.pdf.sheet_absent"
  /// The system does not read it any more with what was added.
  public static let pdfRefused: Self = "folio.pdf.refused"
}

extension FolioError {
  static func damagedPDF(_ detail: String) -> FolioError { FolioError(.pdfDamaged, detail) }
}

/// A line of the list a reader shows beside a PDF, and what is inside it.
public struct PDFOutlineEntry: Hashable, Sendable {
  public let title: String
  /// From 0; nil leads nowhere.
  public let sheet: Int?
  /// What comes to the top of the window, in points from the foot of the paper.
  public let top: Int
  public let children: [PDFOutlineEntry]

  public init(title: String, sheet: Int?, top: Int, children: [PDFOutlineEntry] = []) {
    self.title = title
    self.sheet = sheet
    self.top = top
    self.children = children
  }
}

/// Adds an outline to a finished PDF as an incremental update (ISO 32000-1, 7.5.6): the outline, the catalog anew and a table of where they are, all after the end of the
/// file. What was there stays byte for byte, so a file cut back to its old length is what it was.
public enum PDFOutlineAppender {
  /// `isSound` looks at the file with its outline. When it says no, or the writing fails, the file is cut back.
  public static func append(_ entries: [PDFOutlineEntry], to url: URL, isSound: (URL) -> Bool) throws(FolioError) {
    guard !entries.isEmpty else { return }
    do {
      let update = try update(adding: entries, to: Data(contentsOf: url, options: .alwaysMapped))
      let file = try FileHandle(forWritingTo: url)
      defer { try? file.close() }
      let length = try file.seekToEnd()
      do {
        try file.write(contentsOf: update)
        guard isSound(url) else { throw FolioError(.pdfRefused, "The PDF cannot be read with its outline.") }
      } catch {
        try? file.truncate(atOffset: length)
        throw error
      }
    } catch {
      throw .file(error)
    }
  }

  /// What comes after the end of the file.
  static func update(adding entries: [PDFOutlineEntry], to data: Data) throws(FolioError) -> Data {
    let file = try PDFFile(data)
    var writer = PDFOutlineWriter(file: file, length: data.count, sheets: try file.sheets())
    return try writer.update(adding: entries)
  }
}

private struct PDFOutlineWriter {
  private let file: PDFFile
  private let length: Int
  private let sheets: [PDFReference]
  private var free: Int
  private var bytes = Data("\n".utf8)
  private var offsets: [(object: PDFReference, offset: Int)] = []

  init(file: PDFFile, length: Int, sheets: [PDFReference]) {
    self.file = file
    self.length = length
    self.sheets = sheets
    free = file.size
  }

  mutating func update(adding entries: [PDFOutlineEntry]) throws(FolioError) -> Data {
    let outline = references(1)[0]
    write("<< /Type /Outlines\(try children(entries, of: outline)) >>", as: outline)
    var catalog = try file.catalog()
    catalog["Outlines"] = "\(outline)"
    write(Self.dictionary(catalog), as: file.root)
    finish()
    return bytes
  }

  private mutating func references(_ count: Int) -> [PDFReference] {
    defer { free += count }
    return (free..<free + count).map { PDFReference(number: $0, generation: 0) }
  }

  private mutating func write(_ body: String, as object: PDFReference) {
    offsets.append((object, length + bytes.count))
    bytes.append(PDFScanner.bytes("\(object.number) \(object.generation) obj\n\(body)\nendobj\n"))
  }

  /// Writes the entries and returns what the object above them says of them.
  private mutating func children(_ entries: [PDFOutlineEntry], of parent: PDFReference) throws(FolioError) -> String {
    guard !entries.isEmpty else { return "" }
    let own = references(entries.count)
    for (index, entry) in entries.enumerated() {
      var body = "/Title \(Self.text(entry.title)) /Parent \(parent)"
      if let sheet = entry.sheet {
        guard sheets.indices.contains(sheet) else { throw FolioError(.pdfSheetAbsent, "The PDF has \(sheets.count) sheets and no sheet \(sheet).") }
        body += " /Dest [\(sheets[sheet]) /XYZ null \(entry.top) null]"
      }
      if index > 0 { body += " /Prev \(own[index - 1])" }
      if index < own.count - 1 { body += " /Next \(own[index + 1])" }
      write("<< \(body)\(try children(entry.children, of: own[index])) >>", as: own[index])
    }
    return " /First \(own[0]) /Last \(own[own.count - 1]) /Count \(Self.count(entries))"
  }

  private mutating func finish() {
    let start = length + bytes.count
    let objects = offsets.sorted { $0.object.number < $1.object.number }
    // The catalog keeps its number. All others are new and follow one another.
    var table = "xref\n0 1\n0000000000 65535 f \n"
    for run in [objects.prefix(1), objects.dropFirst()] {
      guard let first = run.first?.object.number else { continue }
      table += "\(first) \(run.count)\n"
      for entry in run { table += "\(Self.padded(entry.offset, to: 10)) \(Self.padded(entry.object.generation, to: 5)) n \n" }
    }
    var trailer = file.trailer
    trailer["Size"] = "\(free)"
    trailer["Prev"] = "\(file.start)"
    table += "trailer\n\(Self.dictionary(trailer))\nstartxref\n\(start)\n%%EOF\n"
    bytes.append(PDFScanner.bytes(table))
  }

  private static func count(_ entries: [PDFOutlineEntry]) -> Int { entries.reduce(entries.count) { $0 + count($1.children) } }

  private static func dictionary(_ members: [String: String]) -> String {
    "<< \(members.sorted { $0.key < $1.key }.map { "/\($0.key) \($0.value)" }.joined(separator: " ")) >>"
  }

  private static func padded(_ number: Int, to width: Int) -> String {
    let digits = String(number)
    return String(repeating: "0", count: max(width - digits.count, 0)) + digits
  }

  /// UTF-16 in hexadecimal, in which nothing needs escaping.
  private static func text(_ words: String) -> String {
    let units = words.utf16.map { $0 < 0x20 ? 0x20 : $0 }
    return "<FEFF" + units.flatMap { unit in [12, 8, 4, 0].map { String(unit >> UInt16($0) & 0xF, radix: 16, uppercase: true) } }.joined() + ">"
  }
}
