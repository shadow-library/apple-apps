import Foundation

enum SearchFolding {
  static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]

  static func contains(_ text: String, _ term: String) -> Bool {
    text.range(of: term, options: options) != nil
  }

  static func isFoldingStable(_ term: String) -> Bool {
    term.unicodeScalars.allSatisfy { (0x3400...0x4DBF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) || (0x3040...0x309F).contains($0.value) }
  }

  static func indexedLength(of term: String) -> Int {
    term.decomposedStringWithCanonicalMapping.unicodeScalars.filter { $0.properties.generalCategory != .nonspacingMark }.count
  }
}

/// Free text never reaches FTS5 as syntax: each term becomes one quoted string, so `*`, `NEAR`, `OR`, parentheses, `-` and column filters are literal characters.
struct SearchQuery: Sendable, Equatable {
  static let maximumLength = 256
  static let maximumTerms = 8
  static let minimumIndexedLength = 3

  let text: String
  let terms: [String]

  init(_ raw: String) throws(SearchIndexError) {
    let normalized = String(raw.precomposedStringWithCanonicalMapping.prefix(Self.maximumLength))
    var terms = [String]()
    var seen = Set<String>()
    var term = ""
    func close() {
      defer { term = "" }
      guard !term.isEmpty, terms.count < Self.maximumTerms, seen.insert(term.folding(options: SearchFolding.options, locale: nil)).inserted else { return }
      terms.append(term)
    }
    for character in normalized {
      if character.isWhitespace || character.unicodeScalars.allSatisfy({ $0.properties.generalCategory == .control }) {
        close()
      } else {
        term.append(character)
      }
    }
    close()
    guard !terms.isEmpty else { throw .emptyQuery }
    self.terms = terms
    self.text = terms.joined(separator: " ")
  }

  var indexedTerms: [String] { terms.filter { SearchFolding.indexedLength(of: $0) >= Self.minimumIndexedLength } }

  var scannedTerms: [String] { terms.filter { SearchFolding.indexedLength(of: $0) < Self.minimumIndexedLength } }

  var matchExpression: String? {
    let indexed = indexedTerms
    guard !indexed.isEmpty else { return nil }
    return indexed.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }.joined(separator: " AND ")
  }
}
