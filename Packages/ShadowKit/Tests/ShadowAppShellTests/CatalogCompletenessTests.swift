import Foundation
import Testing

@Suite("Shell catalog completeness", TestTimeLimit.quick)
struct CatalogCompletenessTests {
  private static let module = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Sources/ShadowAppShell").standardizedFileURL

  private static let tables = ["About", "AISettings", "AppShell", "Demo", "Diagnostics", "Sync", "SyncKeys", "SyncSettings"]

  private static func sources() throws -> [(name: String, text: String)] {
    let files = try #require(FileManager.default.enumerator(at: module, includingPropertiesForKeys: nil))
    return try files.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }.map { ($0.lastPathComponent, try String(contentsOf: $0, encoding: .utf8)) }
  }

  private static func catalogKeys(_ table: String) throws -> Set<String> {
    let data = try Data(contentsOf: module.appending(path: "Resources/\(table).xcstrings"))
    let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    let strings = try #require(root["strings"] as? [String: Any])
    return Set(strings.keys.map(CatalogKeyScan.unspecified))
  }

  @Test("should find every key the shell's sources look up in the catalog they name")
  func shouldFindEveryKeyInItsCatalog() throws {
    let catalogs = try Dictionary(uniqueKeysWithValues: Self.tables.map { ($0, try Self.catalogKeys($0)) })
    var seen: Set<String> = []
    var offenders: [String] = []
    for (name, text) in try Self.sources() {
      let scan = CatalogKeyScan(text)
      offenders += scan.unreadable.map { "\(name):\($0): the key is not a literal" }
      for use in scan.uses {
        seen.insert(use.table)
        if catalogs[use.table]?.contains(use.key) != true { offenders.append("\(name):\(use.line): \(use.table) lacks “\(use.key)”") }
      }
    }
    #expect(offenders.isEmpty, "\(offenders.joined(separator: "\n"))")
    #expect(seen == Set(Self.tables), "tables no source reads: \(Set(Self.tables).subtracting(seen))")
  }

  @Test("should name a table for every lookup in the module's bundle")
  func shouldNameATableForEveryModuleLookup() throws {
    var offenders: [String] = []
    for (name, text) in try Self.sources() {
      let lookups = text.matches(of: #/bundle: \.(?:module|shell)\b/#).count
      let named = text.matches(of: #/(?:tableName|table): "[A-Za-z]+",\s*bundle: \.(?:module|shell)\b/#).count
      if lookups != named { offenders.append("\(name): \(lookups - named)") }
    }
    #expect(offenders.isEmpty, "lookups without a literal table: \(offenders)")
  }

  @Test("should read keys with interpolations, escapes, wrapped arguments and both branches of a choice")
  func shouldReadKeys() {
    let source = #"""
      // Text("Commented out", tableName: "Demo")
      Text(
        "See \(app.name(of: "x")) at \"work\"",
        tableName: "Demo", bundle: .module)
      Text(isOn ? "On" : "Off", tableName: "Sync", bundle: .module)
      String(localized: "Spent \(money(limit))", table: "AISettings", bundle: .module)
      Text(title, tableName: "About", bundle: .module)
      """#
    let scan = CatalogKeyScan(source)

    #expect(scan.uses.map(\.key) == ["See %@ at \"work\"", "On", "Off", "Spent %@"])
    #expect(scan.uses.map(\.table) == ["Demo", "Sync", "Sync", "AISettings"])
    #expect(scan.unreadable == [7])
  }
}

private struct CatalogKeyScan {
  struct Use {
    let table: String
    let key: String
    let line: Int
  }

  private struct Literal {
    let range: Range<Int>
    let key: String
  }

  private(set) var uses: [Use] = []
  private(set) var unreadable: [Int] = []

  static func unspecified(_ key: String) -> String { key.replacing(#/%(?:\d+\$)?(?:lld|llu|ld|lf|@|d|f)/#, with: "%@") }

  init(_ source: String) {
    let characters = Array(source)
    var literals: [Literal] = []
    var code = characters
    var index = 0
    while index < characters.count {
      if characters[index] == "/" && index + 1 < characters.count && characters[index + 1] == "/" {
        while index < characters.count && characters[index] != "\n" {
          code[index] = " "
          index += 1
        }
      } else if characters[index] == "\"" {
        let start = index
        let key = Self.literal(characters, &index)
        literals.append(Literal(range: start..<index, key: key))
      } else {
        index += 1
      }
    }
    for (position, table) in literals.enumerated() {
      let before = String(code[max(0, table.range.lowerBound - 40)..<table.range.lowerBound])
      guard before.contains(#/\b(?:tableName|table):\s*$/#) else { continue }
      let line = characters[..<table.range.lowerBound].count { $0 == "\n" } + 1
      guard position > 0, Self.text(code, literals[position - 1].range.upperBound, table.range.lowerBound).contains(#/^\s*,\s*(?:tableName|table):\s*$/#) else {
        unreadable.append(line)
        continue
      }
      if position > 1, Self.text(code, literals[position - 2].range.upperBound, literals[position - 1].range.lowerBound).contains(#/^\s*:\s*$/#) {
        uses.append(Use(table: table.key, key: literals[position - 2].key, line: line))
      }
      uses.append(Use(table: table.key, key: literals[position - 1].key, line: line))
    }
  }

  private static func text(_ code: [Character], _ from: Int, _ to: Int) -> String { String(code[from..<to]) }

  private static func literal(_ characters: [Character], _ index: inout Int) -> String {
    let isBlock = index + 2 < characters.count && characters[index + 1] == "\"" && characters[index + 2] == "\""
    let quotes = isBlock ? 3 : 1
    index += quotes
    var key = ""
    while index < characters.count {
      let character = characters[index]
      if character == "\"" && (!isBlock || (index + 2 < characters.count && characters[index + 1] == "\"" && characters[index + 2] == "\"")) {
        index += quotes
        break
      }
      guard character == "\\" && index + 1 < characters.count else {
        key += character == "%" ? "%%" : String(character)
        index += 1
        continue
      }
      let escaped = characters[index + 1]
      index += 2
      switch escaped {
      case "(":
        var depth = 1
        while index < characters.count && depth > 0 {
          if characters[index] == "\"" {
            _ = literal(characters, &index)
            continue
          }
          if characters[index] == "(" { depth += 1 }
          if characters[index] == ")" { depth -= 1 }
          index += 1
        }
        key += "%@"
      case "n": key += "\n"
      case "u":
        let digits = characters[(index + 1)...].prefix { $0 != "}" }
        if let scalar = UInt32(String(digits), radix: 16).flatMap(Unicode.Scalar.init) { key.unicodeScalars.append(scalar) }
        index += digits.count + 2
      default: key.append(escaped)
      }
    }
    return key
  }
}
