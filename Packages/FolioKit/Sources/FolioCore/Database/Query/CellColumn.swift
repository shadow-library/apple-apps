import Foundation
import GRDB
import ShadowCore

/// Reads the cells of one column as its property's current type. A stored value of the type's own kind is taken straight from what SQLite found in the record,
/// and only one of another kind is decoded and converted, since a large database has many times more cells than kinds.
struct CellColumn {
  /// What a stored value is, as a number a query can hand over. The order is this query's own.
  private enum Kind: Int {
    case other = 0
    case text, number, option, options, date, checkbox, address, email, phone, relation
  }

  /// The columns `read(_:from:)` takes, from `json_each(members, '$.value')` named `e`.
  static let selection = """
    CASE
      WHEN e.key = 'text' AND e.type = 'array' THEN 1 WHEN e.key = 'number' AND e.type = 'text' THEN 2 WHEN e.key = 'option' AND e.type = 'text' THEN 3
      WHEN e.key = 'options' AND e.type = 'array' THEN 4 WHEN e.key = 'date' AND e.type = 'text' THEN 5 WHEN e.key = 'checkbox' AND e.type IN ('true', 'false') THEN 6
      WHEN e.key = 'url' AND e.type = 'text' THEN 7 WHEN e.key = 'email' AND e.type = 'text' THEN 8 WHEN e.key = 'phone' AND e.type = 'text' THEN 9
      WHEN e.key = 'relation' AND e.type = 'array' THEN 10 ELSE 0
    END,
    CASE WHEN e.key = 'text' AND e.type = 'array'
      THEN (SELECT group_concat(CASE s.type WHEN 'text' THEN s.atom ELSE json_extract(s.value, '$.t') END, '') FROM json_each(e.value) s) ELSE CAST(e.value AS TEXT) END
    """

  let type: PropertyType?
  private let options: OptionList
  private var dates: [String: ComputedValue] = [:]
  private var choices: [String: ComputedValue] = [:]

  init(_ property: PropertyRecord, options: OptionList) {
    type = property.type.known
    self.options = options
  }

  /// What a row without a cell shows.
  var absent: ComputedValue { type == .checkbox ? .flag(false) : .empty }

  /// `members` is the whole record, read only for a value of another kind than the type's.
  mutating func value(kind: Int, text: String?, members: () -> String) -> ComputedValue {
    guard let type else { return .unsupported }
    guard let kind = Kind(rawValue: kind) else { return .unsupported }
    guard let text else { return kind == .text ? .empty : .unsupported }
    switch (type, kind) {
    case (.text, .text), (.url, .address), (.email, .email), (.phone, .phone): return .words(text)
    case (.number, .number):
      if text.utf8.count < 16, let whole = Int64(text) { return .number(Decimal(whole)) }
      return DecimalText.number(text).map { .number($0) } ?? .unsupported
    case (.select, .option), (.status, .option): return options.id(ofText: text).map { .options([$0]) } ?? .empty
    case (.multiSelect, .options): return cached(text, in: \.choices) { options in .choices(Self.ids(text).compactMap(options.id(ofText:))) }
    case (.date, .date): return cached(text, in: \.dates) { _ in DateValue(text).map { .date($0) } ?? .unsupported }
    case (.checkbox, .checkbox): return .flag(text == "1")
    case (.relation, .relation):
      let pages = Self.ids(text).compactMap { PageID($0) }
      return pages.isEmpty ? .empty : .pages(pages)
    default:
      let record = (try? CanonicalJSON.decode(Data(members().utf8), mode: .lenient))?[CellField.value.rawValue].flatMap(CellValue.init(stored:))
      // A related page is named by the engine once it knows the titles.
      if type == .text, case .relation(let pages) = record { return .pages(pages) }
      return CellConversion.value(of: record, as: type, options: options)
    }
  }

  private mutating func cached(_ text: String, in cache: WritableKeyPath<CellColumn, [String: ComputedValue]>, _ make: (OptionList) -> ComputedValue) -> ComputedValue {
    if let known = self[keyPath: cache][text] { return known }
    let value = make(options)
    self[keyPath: cache][text] = value
    return value
  }

  /// The ids in `["…","…"]`; an id holds nothing JSON escapes.
  private static func ids(_ json: String) -> [String] { json.split { $0 == "\"" || $0 == "," || $0 == "[" || $0 == "]" || $0 == " " }.map(String.init) }
}
