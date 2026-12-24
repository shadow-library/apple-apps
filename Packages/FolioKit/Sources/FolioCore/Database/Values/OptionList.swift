import Foundation
import ShadowCore

/// The live options of one property in the owner's order, found by id, by the text of an id and by name.
struct OptionList: Sendable, Equatable {
  static let empty = OptionList([])

  let records: [OptionRecord]
  private let byText: [String: Int]
  private let byName: [String: OptionID]

  init(_ records: [OptionRecord]) {
    self.records = records
    byText = Dictionary(records.enumerated().map { ($1.id.text, $0) }) { first, _ in first }
    byName = Dictionary(records.map { (Self.key($0.name), $0.id) }) { first, _ in first }
  }

  subscript(id: OptionID) -> OptionRecord? { byText[id.text].map { records[$0] } }

  func id(ofText text: String) -> OptionID? { byText[text].map { records[$0].id } }

  func id(named name: String) -> OptionID? { byName[Self.key(name)] }

  /// The options a text names: the whole of it when it is one option's name, or the parts between commas.
  func ids(in text: String) -> [OptionID] {
    if let whole = id(named: text) { return [whole] }
    var seen = Set<OptionID>()
    return Self.names(in: text).compactMap(id(named:)).filter { seen.insert($0).inserted }
  }

  static func names(in text: String) -> [String] {
    var seen = Set<String>()
    return text.split(whereSeparator: { $0 == "," || $0.isNewline }).map { clean(String($0)) }.filter { !$0.isEmpty && seen.insert(key($0)).inserted }
  }

  /// One line without space around it. Names that differ only in case count as one.
  static func clean(_ name: String) -> String { String(name.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(200)) }

  static func key(_ name: String) -> String { TextFolding.caseFolded(clean(name)) }
}

enum TextFolding {
  static func caseFolded(_ text: String) -> String { text.lowercased().precomposedStringWithCanonicalMapping }

  /// Without case, accents and full-width forms, as a search compares.
  static func searchable(_ text: String) -> String {
    if text.utf8.allSatisfy({ $0 < 0x80 }) { return text.lowercased() }
    return text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
  }
}
