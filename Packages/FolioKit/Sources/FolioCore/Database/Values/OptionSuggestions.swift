import Foundation
import ShadowCore

/// The options that changing a property to a select, multi-select or status would need so that its cells keep saying what they say.
public struct OptionSuggestions: Sendable, Equatable {
  public static let maximum = 200

  public let names: [String]
  /// How many further names the most frequent `maximum` leave out. Their cells keep their words and show nothing.
  public let omitted: Int

  /// Nil when the property is gone. Empty for a type without options.
  public static func load(for property: PropertyID, as type: PropertyType, in reads: IndexReads) throws(FolioError) -> OptionSuggestions? {
    guard let record = try reads.property(property) else { return nil }
    let options = OptionList(try reads.options(of: property))
    return OptionSuggestions(for: try reads.cells(of: record).map(\.value), as: type, options)
  }

  init(for cells: [CellValue], as type: PropertyType, _ options: OptionList) {
    var found = [String: (name: String, count: Int)]()
    if type.hasOptions {
      for cell in cells {
        let text: String
        switch cell {
        case .option, .options, .checkbox, .files, .relation, .unknown: continue
        case .text, .number, .date, .url, .email, .phone: text = CellConversion.plainText(of: cell, options: options)
        }
        guard options.id(named: text) == nil else { continue }
        let names = type == .multiSelect ? OptionList.names(in: text) : [OptionList.clean(text)]
        for name in names where !name.isEmpty && options.id(named: name) == nil {
          let key = OptionList.key(name)
          found[key] = (min(found[key]?.name ?? name, name), (found[key]?.count ?? 0) + 1)
        }
      }
    }
    let kept = found.sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }.prefix(Self.maximum)
    names = kept.sorted { first, second in
      let order = first.key.compare(second.key, options: .numeric)
      return order == .orderedSame ? first.key < second.key : order == .orderedAscending
    }.map(\.value.name)
    omitted = found.count - kept.count
  }
}

extension CellValue {
  /// The same value with its options named by other ids.
  func replacing(_ options: [OptionID: OptionID]) -> CellValue {
    switch self {
    case .option(let id): .option(options[id] ?? id)
    case .options(let ids): .options(CellRules.unique(ids.map { options[$0] ?? $0 }))
    default: self
    }
  }
}
