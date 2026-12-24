import Foundation
import ShadowCore

/// What a property takes as a value, whoever gives it.
enum CellRules {
  /// The value as the property keeps it, nil for an empty one. A value of another kind is taken when it says something in the property's type and refused when it
  /// does not. Whether a relation's pages exist is the caller's to check.
  static func normalized(_ value: CellValue?, for property: PropertyRecord, options: OptionList, keeping stored: CellValue? = nil) throws(FolioError) -> CellValue? {
    guard let type = property.type.known else { throw FolioError(.databaseUnsupportedType, "\(property.type.rawValue) is not a type this version can write.") }
    guard !type.isComputed else { throw .computedField(.property(property.id)) }
    guard let value, !value.isEmpty else { return nil }
    let result: CellValue?
    switch type {
    case .text:
      if case .text = value { result = value } else { result = .text(RichText(CellConversion.plainText(of: value, options: options))) }
    case .number:
      result = CellConversion.value(of: value, as: .number, options: options).number.flatMap { $0.isFinite ? .number($0) : nil }
    case .select, .status:
      let ids = choices(in: value, options, splitting: false)
      guard let id = ids.last, options[id] != nil else { throw .unknownOption(property.id) }
      result = .option(id)
    case .multiSelect:
      // Deleted options stay in the cell, out of sight, so that they are back where they were when they are restored.
      let deleted = choices(in: stored, options, splitting: true).filter { options[$0] == nil }
      let ids = choices(in: value, options, splitting: true)
      guard !ids.isEmpty, ids.allSatisfy({ options[$0] != nil || deleted.contains($0) }) else { throw .unknownOption(property.id) }
      result = .options(unique(ids + deleted))
    case .date:
      guard case .date(let date) = CellConversion.value(of: value, as: .date, options: options) else { throw .invalidValue(property) }
      result = .date(date.ordered)
    case .checkbox:
      if case .text(let text) = value {
        guard let flag = CellConversion.flag(in: text.plain) else { throw .invalidValue(property) }
        result = .checkbox(flag)
      } else {
        result = .checkbox(CellConversion.value(of: value, as: .checkbox, options: options) == .flag(true))
      }
    case .url: result = CellConversion.value(of: value, as: .url, options: options).text.flatMap(CellConversion.address).map { .url($0) }
    case .email: result = CellConversion.value(of: value, as: .email, options: options).text.flatMap(CellConversion.email).map { .email($0) }
    case .phone: result = CellConversion.value(of: value, as: .phone, options: options).text.flatMap(CellConversion.phone).map { .phone($0) }
    case .files: if case .files = value { result = value } else { result = nil }
    case .relation:
      guard case .relation(let pages) = value else { throw .invalidValue(property) }
      result = .relation(limited(unique(pages), property.config))
    case .rollup, .formula, .createdTime, .editedTime: result = nil
    }
    guard let result else { throw .invalidValue(property) }
    return result.isEmpty ? nil : result
  }

  /// A relation to one page keeps the page added last.
  static func limited(_ pages: [PageID], _ config: PropertyConfig) -> [PageID] { config.limitsToOne ? Array(pages.suffix(1)) : pages }

  static func unique<Element: Hashable>(_ elements: [Element]) -> [Element] {
    var seen = Set<Element>()
    return elements.filter { seen.insert($0).inserted }
  }

  private static func choices(in value: CellValue?, _ options: OptionList, splitting: Bool) -> [OptionID] {
    switch value {
    case .option(let id): return [id]
    case .options(let ids): return unique(ids)
    case let value?:
      guard case .options(let ids) = CellConversion.value(of: value, as: splitting ? .multiSelect : .select, options: options) else { return [] }
      return ids
    case nil: return []
    }
  }
}

extension ComputedValue {
  var text: String? { if case .text(let text) = self { text } else { nil } }
  var number: Decimal? { if case .number(let number) = self { number } else { nil } }
}

extension DateValue {
  /// The end after the start, and none when it adds nothing.
  var ordered: DateValue {
    guard let end else { return self }
    if end < start { return DateValue(end, minute: endMinute, end: start, endMinute: startMinute) }
    guard end == start else { return self }
    guard let startMinute, let endMinute, startMinute != endMinute else { return DateValue(start, minute: startMinute) }
    return DateValue(start, minute: min(startMinute, endMinute), end: end, endMinute: max(startMinute, endMinute))
  }

  /// The same date with its first day elsewhere; a range keeps its length.
  func moved(to day: CivilDate) -> DateValue {
    DateValue(day, minute: startMinute, end: end.map { $0.adding(days: day.dayNumber - start.dayNumber) }, endMinute: endMinute)
  }
}
