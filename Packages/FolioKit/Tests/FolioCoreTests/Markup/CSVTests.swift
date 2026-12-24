import Foundation
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("CSV", TestTimeLimit.quick)
struct CSVTests {
  private func rows(_ text: String) throws -> [[String]] { try CSVReader.read(text).rows }

  @Test func shouldReadWhatTheStandardDescribes() throws {
    #expect(try rows("a,b,c\r\n1,\"two, \"\"2\"\"\",\"line\r\nbreak\"\r\n") == [["a", "b", "c"], ["1", "two, \"2\"", "line\nbreak"]])
    #expect(try rows("a,b\n\"\",") == [["a", "b"]])
    #expect(try rows("a,b\n,x\n") == [["a", "b"], ["", "x"]])
    #expect(try rows("a,b\rc,d") == [["a", "b"], ["c", "d"]])
  }

  @Test func shouldMakeRowsOfOneWidth() throws {
    #expect(try rows("a,b,c\n1\n1,2,3,4\n\n5,6") == [["a", "b", "c", ""], ["1", "", "", ""], ["1", "2", "3", "4"], ["5", "6", "", ""]])
    #expect(try rows("a,b,,\n1,2,,\n,,,\n,,,\n") == [["a", "b"], ["1", "2"]])
    #expect(try rows("Name\na\n\nb\n\n") == [["Name"], ["a"], [""], ["b"]])
    for empty in ["", "\n", "\r\n\r\n", "\u{FEFF}", ",,,"] { #expect(try rows(empty).isEmpty) }
  }

  @Test(arguments: [
    ("a,b\n1,2", CSVSeparator.comma), ("a;b\n1,5;2,5\n3,0;4,1", .semicolon), ("a\tb, c\n1\t2, 3", .tab), ("a|b\n1|2", .bar), ("one\ntwo, too", .comma),
    ("sep=;\na;b,c\n1;2", .semicolon),
    ("Name,Tags\nx,a;b\ny,c;d", .comma), ("\"a;b\",c\n1,2", .comma), ("Text\na;b\nc", .comma),
  ])
  func shouldFindTheSeparator(_ text: String, _ separator: CSVSeparator) throws { #expect(try CSVReader.read(text).separator == separator) }

  @Test func shouldTakeTheSeparatorItIsTold() throws {
    #expect(try CSVReader.read("a;b,c", separator: .comma).rows == [["a;b", "c"]])
    #expect(try CSVReader.read("sep=;\r\na;b").rows == [["a", "b"]])
  }

  @Test func shouldNotLoseTheRestToAStrayQuote() throws {
    #expect(try rows("a,b\n\"1,2\n3,4") == [["a", "b"], ["\"1", "2"], ["3", "4"]])
    #expect(try rows("a,5\" pipe\n\"x\" y,z") == [["a", "5\" pipe"], ["x y", "z"]])
    #expect(try rows("a, \"b, c\"\n1, 2") == [["a", "b, c"], ["1", " 2"]])
    let stray = String(repeating: "\"a,b\n", count: 20_001)
    let kept = try rows(stray)
    #expect(!kept.isEmpty)
  }

  @Test func shouldReadEveryEncodingSpreadsheetsWrite() throws {
    let text = "Größe,Preis\n5,7 €\n"
    let wanted = [["Größe", "Preis"], ["5", "7 €"]]
    let little = Data(text.utf16.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] })
    let big = Data(text.utf16.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xFF)] })
    let windows = Data([0x47, 0x72, 0xF6, 0xDF, 0x65, 0x2C] + Array("Preis\n5,7 ".utf8) + [0x80, 0x0A])
    for data in [Data(text.utf8), Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8), Data([0xFF, 0xFE]) + little, little, Data([0xFE, 0xFF]) + big, big, windows] {
      #expect(try CSVReader.read(data).rows == wanted)
    }
  }

  @Test func shouldRefuseWhatIsNoText() {
    #expect { try CSVReader.read(Data([0x89, 0x50, 0x4E, 0x47, 0, 0, 0, 1, 0, 0xFF, 0, 0, 0x33])) } throws: { ($0 as? FolioError)?.reason == .markupUnreadable }
    #expect { try CSVReader.read("a\nb\nc", limits: MarkupLimits(blocks: 2)) } throws: { ($0 as? FolioError)?.reason == .markupTooLarge }
    // One wide row must not make all the others as wide.
    let wide = String(repeating: ",", count: 10_000) + "x\n" + String(repeating: "a\n", count: 10_000)
    #expect { try CSVReader.read(wide) } throws: { ($0 as? FolioError)?.reason == .markupTooLarge }
  }

  @Test func shouldKeepADamagedLetterFromSpoilingTheRest() throws {
    var data = Data("Größe,Länge,Öl,Übung,Ähre,größer,schön,für,über,Tür".utf8)
    data.append(0xC3)
    #expect(try MarkupText.decode(data).hasPrefix("Größe,Länge"))
  }

  @Test func shouldTakeAPageAtItsWord() throws {
    let html = Data("<meta charset=\"windows-1251\"><p>".utf8) + Data([0xCF, 0xF0, 0xE8, 0xE2, 0xE5, 0xF2])
    #expect(try MarkupText.decode(html).hasSuffix("Привет"))
  }

  @Test func shouldQuoteOnlyWhatNeedsIt() {
    #expect(CSVWriter.text([["a", "b c", "d,e", "f\"g", "h\ni", " j"], ["", "1.5", "-2"]]) == "a,b c,\"d,e\",\"f\"\"g\",\"h\ni\",\" j\"\r\n,1.5,-2\r\n")
    #expect(CSVWriter.text([[""], ["a"]]) == "\"\"\r\na\r\n")
    #expect(CSVWriter.data([["ä"]]) == Data([0xEF, 0xBB, 0xBF, 0xC3, 0xA4, 0x0D, 0x0A]))
  }

  @Test func shouldKeepFormulasFromRunning() {
    var options = CSVWriter.Options()
    options.protectsFormulas = true
    let cells = ["=1+1", "+cmd|' /C calc'!A0", "-2+3", "@SUM(A1)", "\t=1", "-5", "+49 170 123", "-1,234.5", "a=b", ""]
    #expect(CSVWriter.text([cells], options: options) == "'=1+1,'+cmd|' /C calc'!A0,'-2+3,'@SUM(A1),'\t=1,-5,+49 170 123,\"-1,234.5\",a=b,\r\n")
    #expect(CSVWriter.text([cells]).hasPrefix("=1+1,"))
  }

  @Test func shouldReadWhatItWrote() throws {
    try forAll(iterations: 400) { generator in
      let width = generator.int(in: 1...5)
      var rows = (0..<generator.int(in: 1...6)).map { _ in
        (0..<width).map { _ in
          generator.chance(0.4)
            ? generator.unicodeString(maxLength: 8).withPlainBreaks.replacing("\0", with: "") : generator.pick(from: ["", "a", "\"", ",", ";\t|", "\n", " x ", "sep=;", "'"])
        }
      }
      // Empty columns and rows at the end are no data.
      rows[0][width - 1] = "end"
      rows[rows.count - 1][0] = "last"
      var options = CSVWriter.Options()
      options.separator = generator.pick(from: CSVSeparator.allCases)
      let read = try CSVReader.read(CSVWriter.data(rows, options: options), separator: options.separator).rows
      #expect(read == rows)
    }
  }
}
