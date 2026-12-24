import Foundation
import ShadowCore

@testable import FolioCore

/// A database with a field of every kind and one row of it, for formulas to read. The row's day is Monday, March 9, 2026, at 9:30.
struct FormulaSample {
  static let shared = FormulaSample()

  static let status = OptionID(id(100))
  static let red = OptionID(id(101))
  static let blue = OptionID(id(102))
  static let site = PageID(id(110))
  static let book = PageID(id(111))
  static let lost = PageID(id(112))
  static let tag = TagID(id(120))
  static let today = CivilDate(dayNumber: 20_521)

  let fields: [FormulaField]
  let text: FormulaText
  private let values: [FieldKey: ComputedValue]

  private init() {
    var fields = [
      FormulaField(.title, named: "Name"), FormulaField(.created, named: "Created"), FormulaField(.edited, named: "Edited"), FormulaField(.tags, named: "Tags"),
    ]
    var values: [FieldKey: ComputedValue] = [
      .title: .text("Plan"), .created: .date(Self.date("2026-03-01T08:00")), .edited: .date(Self.date("2026-03-09T09:15")), .tags: .tags([Self.tag]),
    ]
    func add(_ number: Int, _ name: String, _ type: PropertyType, _ value: ComputedValue, _ configure: (inout PropertyConfig) -> Void = { _ in }) {
      var config = PropertyConfig()
      configure(&config)
      let id = PropertyID(Self.id(number))
      fields.append(FormulaField(PropertyRecord(id: id, database: PageID(Self.id(0)), name: name, type: type, config: config, rank: .first)))
      values[.property(id)] = value
    }
    add(1, "Price", .number, .number(12.5))
    add(2, "Nothing", .number, .empty)
    add(3, "Note", .text, .text("Two words"))
    add(4, "Done", .checkbox, .flag(true))
    add(5, "Due date", .date, .date(Self.date("2026-03-12")))
    add(6, "Trip", .date, .date(Self.date("2026-03-09T10:00/2026-03-11T18:30")))
    add(7, "Status", .status, .options([Self.status]))
    add(8, "Colors", .multiSelect, .options([Self.red, Self.blue]))
    add(9, "Project", .relation, .pages([Self.site]))
    add(10, "Related", .relation, .pages([Self.site, Self.book]))
    add(11, "Prices", .rollup, .list([.number(3), .empty, .number(1), .number(2)]))
    add(12, "Broken", .rollup, .error("folio.value.broken_rollup")) { $0.rollupFunction = .sum }
    add(13, "Twice", .formula, .number(25)) { $0.formula = "prop(\"\(Self.id(1).uuidString.lowercased())\") * 2" }
    add(14, "Mixed", .rollup, .list([.number(1), .error("folio.value.loop")]))
    add(15, "Empty text", .text, .empty)
    self.fields = fields
    self.values = values
    text = FormulaText(fields)
  }

  static func id(_ number: Int) -> UUID { UUID(uuidString: "0190f3a0-0000-7000-8000-" + String(format: "%012d", number)) ?? UUID() }

  static func date(_ text: String) -> DateValue { DateValue(text) ?? DateValue(today) }

  static func key(_ number: Int) -> FieldKey { .property(PropertyID(id(number))) }

  var row: FormulaRow {
    let values = values
    return FormulaRow(
      today: Self.today, minute: 9 * 60 + 30, value: { values[$0] ?? .error("folio.value.absent_property") },
      optionName: { [Self.status: "In progress", Self.red: "Red", Self.blue: "Blue"][$0] }, pageTitle: { [Self.site: "Website", Self.book: "Book"][$0] },
      tagName: { [Self.tag: "home"][$0] })
  }

  /// What a formula gives that names properties the way the owner types them.
  func value(_ typed: String) -> ComputedValue {
    do {
      return FormulaEngine.compile(try text.stored(typed)).value(for: row)
    } catch {
      return .error(error.code)
    }
  }

  /// The value in words, and an error as `!` with the last part of its code.
  func words(_ typed: String) -> String {
    let value = value(typed)
    if case .error(let code) = value { return "!" + (code.split(separator: ".").last ?? "") }
    return FormulaValues(row: row).words(of: value)
  }
}
