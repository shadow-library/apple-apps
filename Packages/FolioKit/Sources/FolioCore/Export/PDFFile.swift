import Foundation

struct PDFReference: Hashable, CustomStringConvertible {
  let number: Int
  let generation: Int

  var description: String { "\(number) \(generation) R" }
}

/// Just enough of a PDF to find its catalog and its sheets.
struct PDFFile {
  /// Where its newest table of objects stands.
  let start: Int
  /// The members of the newest table's trailer, as they are written.
  let trailer: [String: String]
  let root: PDFReference
  /// The first number no object has.
  let size: Int
  private let data: Data
  private let offsets: [Int: Int]

  init(_ data: Data) throws(FolioError) {
    guard let mark = data.range(of: Data("startxref".utf8), options: .backwards) else { throw .damagedPDF("The PDF has no end.") }
    var scanner = PDFScanner(data, at: mark.upperBound - data.startIndex)
    guard let start = scanner.integer() else { throw .damagedPDF("The PDF has no end.") }
    var offsets: [Int: Int] = [:]
    var trailers: [[String: String]] = []
    var seen = Set<Int>()
    var next: Int? = start
    while let place = next {
      guard seen.insert(place).inserted else { throw .damagedPDF("The tables of the PDF lead in a circle.") }
      let trailer = try Self.table(at: place, of: data, into: &offsets)
      trailers.append(trailer)
      next = trailer["Prev"].flatMap(PDFScanner.number)
    }
    trailer = trailers[0]
    guard trailer["Encrypt"] == nil else { throw FolioError(.pdfUnsupported, "The PDF is encrypted.") }
    guard let root = trailer["Root"].flatMap(PDFScanner.reference), let size = trailer["Size"].flatMap(PDFScanner.number) else {
      throw .damagedPDF("The trailer of the PDF is not whole.")
    }
    self.start = start
    self.root = root
    self.size = size
    self.data = data
    self.offsets = offsets
  }

  /// Returns the members of its trailer. The newest table is read first, so what is known already stands, and an object that was freed is nowhere.
  private static func table(at place: Int, of data: Data, into offsets: inout [Int: Int]) throws(FolioError) -> [String: String] {
    var scanner = PDFScanner(data, at: place)
    guard scanner.take("xref") else {
      throw scanner.integer() == nil ? .damagedPDF("The PDF has no table of objects.") : FolioError(.pdfUnsupported, "The PDF has a compressed table of objects.")
    }
    while !scanner.take("trailer") {
      guard let first = scanner.integer(), let count = scanner.integer() else { throw .damagedPDF("The table of objects of the PDF is not whole.") }
      for number in first..<first + count {
        guard let offset = scanner.integer(), scanner.integer() != nil, let kind = scanner.word() else { throw .damagedPDF("The table of objects of the PDF is not whole.") }
        if offsets[number] == nil { offsets[number] = kind == "n" ? offset : -1 }
      }
    }
    return try scanner.members()
  }

  func catalog() throws(FolioError) -> [String: String] { try members(of: root) }

  /// In reading order.
  func sheets() throws(FolioError) -> [PDFReference] {
    guard let pages = try catalog()["Pages"].flatMap(PDFScanner.reference) else { throw .damagedPDF("The PDF has no sheets.") }
    var sheets: [PDFReference] = []
    var seen = Set<PDFReference>()
    var waiting = [pages]
    while let node = waiting.popLast() {
      guard seen.insert(node).inserted else { throw .damagedPDF("The sheets of the PDF lead in a circle.") }
      if let kids = try members(of: node)["Kids"] {
        waiting += PDFScanner.references(kids).reversed()
      } else {
        sheets.append(node)
      }
    }
    return sheets
  }

  func members(of object: PDFReference) throws(FolioError) -> [String: String] {
    var scanner = PDFScanner(data, at: offsets[object.number] ?? -1)
    guard scanner.integer() == object.number, scanner.integer() == object.generation, scanner.take("obj") else {
      throw .damagedPDF("Object \(object.number) of the PDF is not where its table says.")
    }
    return try scanner.members()
  }
}
