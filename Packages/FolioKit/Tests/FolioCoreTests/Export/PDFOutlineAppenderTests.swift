import Foundation
import Testing

@testable import FolioCore

@Suite("The outline of a PDF", TestTimeLimit.quick)
struct PDFOutlineAppenderTests {
  /// Three levels, over all three sheets.
  private static let entries = [
    PDFOutlineEntry(
      title: "Plan", sheet: 0, top: 100,
      children: [
        PDFOutlineEntry(title: "Alpha", sheet: 0, top: 60, children: [PDFOutlineEntry(title: "Deep", sheet: 1, top: 80)]), PDFOutlineEntry(title: "Omega", sheet: 1, top: 20),
      ]),
    PDFOutlineEntry(title: "End", sheet: 2, top: 90),
  ]

  private func outlined(_ entries: [PDFOutlineEntry] = entries, _ data: Data = SmallPDF.file()) throws -> Data { try data + PDFOutlineAppender.update(adding: entries, to: data) }

  private func reason(adding entries: [PDFOutlineEntry] = entries, to data: Data) -> FolioError.Code? {
    do {
      _ = try PDFOutlineAppender.update(adding: entries, to: data)
      return nil
    } catch {
      return error.reason
    }
  }

  @Test("should be written after the end of the file, as the standard has it")
  func shouldBeAStandardUpdate() throws {
    let file = SmallPDF.file(catalog: "")
    let update = try PDFOutlineAppender.update(adding: [PDFOutlineEntry(title: "Hi", sheet: 1, top: 90)], to: file)
    #expect(
      String(decoding: update, as: UTF8.self) == """

        9 0 obj
        << /Title <FEFF00480069> /Parent 8 0 R /Dest [5 0 R /XYZ null 90 null] >>
        endobj
        8 0 obj
        << /Type /Outlines /First 9 0 R /Last 9 0 R /Count 1 >>
        endobj
        1 0 obj
        << /Outlines 8 0 R /Pages 2 0 R /Type /Catalog >>
        endobj
        xref
        0 1
        0000000000 65535 f 
        1 1
        0000000883 00000 n 
        8 2
        0000000812 00000 n 
        0000000723 00000 n 
        trailer
        << /Prev 498 /Root 1 0 R /Size 10 >>
        startxref
        948
        %%EOF

        """)
  }

  @Test("should list its entries in order, each under the one it belongs to")
  func shouldListEntries() throws {
    let lines = try WalkedOutline(of: outlined()).lines
    #expect(lines.map { String(repeating: "-", count: $0.depth) + $0.title } == ["Plan", "-Alpha", "--Deep", "-Omega", "End"])
  }

  @Test("should be the same when it is read from its end")
  func shouldLinkBackwards() throws {
    let lines = try WalkedOutline(of: outlined(), backwards: true).lines
    #expect(lines.map { String(repeating: "-", count: $0.depth) + $0.title } == ["End", "Plan", "-Omega", "-Alpha", "--Deep"])
  }

  @Test("should tell each entry what it is under")
  func shouldLinkParents() throws {
    let lines = try WalkedOutline(of: outlined()).lines
    #expect(lines.filter { !$0.knowsParent } == [])
  }

  @Test("should count all entries, those inside others too")
  func shouldCountEntries() throws {
    let file = try PDFFile(outlined())
    let outline = try #require(try file.catalog()["Outlines"].flatMap(PDFScanner.reference))
    #expect(try file.members(of: outline)["Count"] == "5")
  }

  @Test("should lead each entry to its place, whatever the numbers of the sheets are")
  func shouldLeadToSheets() throws {
    let lines = try WalkedOutline(of: outlined()).lines
    #expect(
      lines.map(\.target) == ["[7 0 R /XYZ null 100 null]", "[7 0 R /XYZ null 60 null]", "[5 0 R /XYZ null 80 null]", "[5 0 R /XYZ null 20 null]", "[6 0 R /XYZ null 90 null]"])
  }

  @Test("should list an entry that is on no sheet and lead it nowhere")
  func shouldListWithoutASheet() throws {
    let lines = try WalkedOutline(of: outlined([PDFOutlineEntry(title: "Gone", sheet: nil, top: 0)])).lines
    #expect(lines == [WalkedOutline.Line(title: "Gone", depth: 0, target: nil, knowsParent: true)])
  }

  @Test("should write any title, a line break in it as a space")
  func shouldWriteTitles() throws {
    let lines = try WalkedOutline(of: outlined([PDFOutlineEntry(title: "Plan (a\\) 🌱 مرحبا\nnext", sheet: 0, top: 0)])).lines
    #expect(lines.map(\.title) == ["Plan (a\\) 🌱 مرحبا next"])
  }

  @Test("should keep all else the catalog held")
  func shouldKeepTheCatalog() throws {
    let catalog = try PDFFile(outlined()).catalog()
    #expect(try catalog.filter { $0.key != "Outlines" } == PDFFile(SmallPDF.file()).catalog())
  }

  @Test("should keep a text of the catalog byte for byte")
  func shouldKeepBytes() throws {
    let update = try PDFOutlineAppender.update(adding: Self.entries, to: SmallPDF.file())
    #expect(update.range(of: SmallPDF.bytes("/Lang (en\\)\u{E9}\u{FF})")) != nil)
  }

  @Test("should keep what the trailer names")
  func shouldKeepTheTrailer() throws {
    let trailer = try PDFFile(outlined(Self.entries, SmallPDF.file(trailer: "/Info 6 0 R /ID [ <00aa>\n<00bb> ]"))).trailer
    #expect(trailer.filter { ["Info", "ID"].contains($0.key) } == ["Info": "6 0 R", "ID": "[ <00aa>\n<00bb> ]"])
  }

  @Test("should take the place of an outline that is there")
  func shouldReplaceAnOutline() throws {
    let lines = try WalkedOutline(of: outlined([PDFOutlineEntry(title: "New", sheet: 0, top: 0)], outlined())).lines
    #expect(lines.map(\.title) == ["New"])
  }

  @Test("should read a file whose lines end as on Windows")
  func shouldReadReturns() throws {
    let lines = try WalkedOutline(of: outlined(Self.entries, SmallPDF.file(lineBreak: "\r\n"))).lines
    #expect(lines.last?.target == "[6 0 R /XYZ null 90 null]")
  }

  @Test("should refuse a sheet the file does not have")
  func shouldRefuseAnotherSheet() {
    #expect(reason(adding: [PDFOutlineEntry(title: "Far", sheet: 3, top: 0)], to: SmallPDF.file()) == .pdfSheetAbsent)
  }

  @Test("should refuse a compressed table of objects")
  func shouldRefuseACompressedTable() {
    #expect(reason(to: SmallPDF.bytes("%PDF-1.5\n1 0 obj\n<< /Type /XRef >>\nendobj\nstartxref\n9\n%%EOF\n")) == .pdfUnsupported)
  }

  @Test("should refuse an encrypted file")
  func shouldRefuseEncryption() {
    #expect(reason(to: SmallPDF.file(trailer: "/Encrypt 6 0 R")) == .pdfUnsupported)
  }

  @Test("should refuse a file that was cut short")
  func shouldRefuseACutFile() {
    #expect(reason(to: SmallPDF.file().prefix(300)) == .pdfDamaged)
  }

  @Test("should refuse tables that lead in a circle")
  func shouldRefuseACircle() throws {
    let start = try PDFFile(SmallPDF.file()).start
    #expect(reason(to: SmallPDF.file(trailer: "/Prev \(start)")) == .pdfDamaged)
  }

  @Test("should refuse a table that counts further than numbers go")
  func shouldRefuseAnEndlessTable() {
    #expect(reason(to: SmallPDF.bytes("%PDF-1.3\nxref\n1 9223372036854775807\nstartxref\n9\n%%EOF\n")) == .pdfDamaged)
  }

  @Test("should refuse a text without an end")
  func shouldRefuseAnOpenText() {
    #expect(reason(to: SmallPDF.bytes("%PDF-1.3\nstartxref 22\nxref\ntrailer\n<< /ID <00")) == .pdfDamaged)
  }
}

@Suite("A PDF that gets an outline", TestTimeLimit.quick)
struct OutlinedPDFTests {
  private static let entry = PDFOutlineEntry(title: "Plan", sheet: 0, top: 100)

  /// What the file holds after an outline was added, or was to be added, to one that held `data`.
  private func file(_ data: Data = SmallPDF.file(), adding entries: [PDFOutlineEntry] = [entry], isSound: Bool = true) throws -> Data {
    let folder = try ArchiveFolder()
    let url = folder.file("Plan.pdf")
    try data.write(to: url)
    try? PDFOutlineAppender.append(entries, to: url) { _ in isSound }
    return try Data(contentsOf: url)
  }

  @Test("should have it")
  func shouldHaveAnOutline() throws {
    #expect(try WalkedOutline(of: file()).lines.map(\.title) == ["Plan"])
  }

  @Test("should begin with every byte it had")
  func shouldKeepItsBytes() throws {
    let old = SmallPDF.file()
    #expect(try file().prefix(old.count) == old)
  }

  @Test("should be shown to the system with its outline")
  func shouldBeLookedAt() throws {
    let folder = try ArchiveFolder()
    let url = folder.file("Plan.pdf")
    try SmallPDF.file().write(to: url)
    var seen = Data()
    try PDFOutlineAppender.append([Self.entry], to: url) { shown in
      seen = (try? Data(contentsOf: shown)) ?? Data()
      return true
    }
    #expect(try WalkedOutline(of: seen).lines.map(\.title) == ["Plan"])
  }

  @Test("should say that the system does not read it")
  func shouldSayThatItIsRefused() throws {
    let folder = try ArchiveFolder()
    let url = folder.file("Plan.pdf")
    try SmallPDF.file().write(to: url)
    let error = #expect(throws: FolioError.self) { try PDFOutlineAppender.append([Self.entry], to: url) { _ in false } }
    #expect(error?.reason == .pdfRefused)
  }

  @Test("should be as it was when the system does not read it with its outline")
  func shouldBeCutBack() throws {
    #expect(try file(isSound: false) == SmallPDF.file())
  }

  @Test("should be as it was when it cannot be read")
  func shouldStayWhenDamaged() throws {
    let damaged = Data(SmallPDF.file().prefix(300))
    #expect(try file(damaged) == damaged)
  }

  @Test("should be as it was when there is nothing to list")
  func shouldStayWithoutEntries() throws {
    #expect(try file(adding: []) == SmallPDF.file())
  }
}
