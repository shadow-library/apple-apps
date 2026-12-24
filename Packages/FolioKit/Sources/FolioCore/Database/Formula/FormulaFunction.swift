/// The functions by the names formulas call them, which are frozen: a synced property carries them. Their case does not matter in a formula.
public enum FormulaFunction: String, CaseIterable, Hashable, Sendable {
  case prop
  case `let`
  case lets
  case `if`
  case ifs
  case ifError
  case empty
  case format
  case length
  case contains
  case startsWith
  case endsWith
  case lower
  case upper
  case trim
  case replace
  case replaceAll
  case split
  case join
  case substring
  case `repeat`
  case test
  case match
  case toNumber
  case round
  case floor
  case ceil
  case abs
  case sign
  case min
  case max
  case sum
  case mean
  case median
  case sqrt
  case pow
  case mod
  case now
  case today
  case dateAdd
  case dateSubtract
  case dateBetween
  case dateStart
  case dateEnd
  case dateRange
  case year
  case month
  case day
  case weekday
  case week
  case hour
  case minute
  case formatDate
  case parseDate
  case first
  case last
  case at
  case slice
  case sort
  case reverse
  case unique
  case count
  case filter
  case map
  case some
  case every
  case find
  case flat
  case includes
  case concat
  case name
  case id

  private static let byName = Dictionary(uniqueKeysWithValues: allCases.map { ($0.rawValue.lowercased(), $0) })

  init?(calling name: String) {
    guard let function = Self.byName[name.lowercased()] else { return nil }
    self = function
  }

  /// Whether the arguments after the first are worked out for each item of a list, with `current` and `index` standing for the item and its place.
  var visitsItems: Bool {
    switch self {
    case .sort, .count, .filter, .map, .some, .every, .find: true
    default: false
    }
  }

  /// Whether it can be called as `value.function()`.
  public var isMethod: Bool { self != .prop && self != .let && self != .lets && !signature.parameters.isEmpty }
}

/// What a formula or a part of it gives, as far as that is known before it is worked out.
public enum FormulaType: String, CaseIterable, Hashable, Sendable {
  case number
  case text
  case date
  case flag
  /// A list, and the pages, tags or files a property holds.
  case list
  case unknown
}

public struct FormulaParameter: Hashable, Sendable {
  public enum Kind: Hashable, Sendable {
    case any
    case text
    /// Text in which `*` stands for any characters and `?` for one.
    case pattern
    case number
    case wholeNumber
    /// A number, a check, or a text that says a number.
    case numberSource
    /// Numbers, and lists of numbers.
    case numbers
    /// Numbers or dates, and lists of either.
    case numbersOrDates
    case flag
    case date
    /// The name of a unit of time, a case of `FormulaUnit`.
    case unit
    case list
    case textOrList
    /// Pages, and whatever else has a name: options, tags and files.
    case named
    case page
    /// Worked out for each item, which `current` stands for.
    case eachItem
    case eachItemFlag
    case variableName
    case propertyName
  }

  public let name: String
  public let kind: Kind
  public let isOptional: Bool

  init(_ name: String, _ kind: Kind, optional: Bool = false) {
    self.name = name
    self.kind = kind
    isOptional = optional
  }
}

public struct FormulaSignature: Hashable, Sendable {
  public let parameters: [FormulaParameter]
  /// The parameters that can be given again and again, one after the other; empty for a fixed number of arguments.
  public let repeated: Range<Int>
  public let result: FormulaType

  init(_ parameters: [FormulaParameter], repeated: Range<Int> = 0..<0, _ result: FormulaType) {
    self.parameters = parameters
    self.repeated = repeated
    self.result = result
  }

  public var argumentCount: ClosedRange<Int> {
    let required = parameters.count { !$0.isOptional }
    return required...(repeated.isEmpty ? parameters.count : .max)
  }

  /// The parameter an argument stands for; nil when there is none so far along.
  public func parameter(at index: Int) -> FormulaParameter? {
    guard index >= repeated.upperBound, !repeated.isEmpty else { return parameters.indices.contains(index) ? parameters[index] : nil }
    return parameters[repeated.lowerBound + (index - repeated.lowerBound) % repeated.count]
  }

  /// The parameters as the owner reads them: `list, condition?` and `condition, value, …`.
  public var text: String {
    var names = parameters.map { $0.name + ($0.isOptional ? "?" : "") }
    if !repeated.isEmpty { names.insert("\u{2026}", at: repeated.upperBound) }
    return names.joined(separator: ", ")
  }
}

extension FormulaFunction {
  public var signature: FormulaSignature {
    func one(_ name: String, _ kind: FormulaParameter.Kind, _ result: FormulaType) -> FormulaSignature { FormulaSignature([FormulaParameter(name, kind)], result) }
    let list = FormulaParameter("list", .list)
    let text = FormulaParameter("text", .text)
    let date = FormulaParameter("date", .date)
    switch self {
    case .prop: return one("name", .propertyName, .unknown)
    case .let: return FormulaSignature([FormulaParameter("name", .variableName), FormulaParameter("value", .any), FormulaParameter("result", .any)], .unknown)
    case .lets: return FormulaSignature([FormulaParameter("name", .variableName), FormulaParameter("value", .any), FormulaParameter("result", .any)], repeated: 0..<2, .unknown)
    case .if: return FormulaSignature([FormulaParameter("condition", .flag), FormulaParameter("value", .any), FormulaParameter("otherwise", .any, optional: true)], .unknown)
    case .ifs: return FormulaSignature([FormulaParameter("condition", .flag), FormulaParameter("value", .any)], repeated: 0..<2, .unknown)
    case .ifError: return FormulaSignature([FormulaParameter("value", .any), FormulaParameter("otherwise", .any)], .unknown)
    case .empty: return one("value", .any, .flag)
    case .format: return one("value", .any, .text)
    case .length: return one("textOrList", .textOrList, .number)
    case .contains: return FormulaSignature([text, FormulaParameter("part", .text)], .flag)
    case .startsWith: return FormulaSignature([text, FormulaParameter("start", .text)], .flag)
    case .endsWith: return FormulaSignature([text, FormulaParameter("end", .text)], .flag)
    case .lower, .upper, .trim: return FormulaSignature([text], .text)
    case .replace, .replaceAll: return FormulaSignature([text, FormulaParameter("part", .text), FormulaParameter("replacement", .text)], .text)
    case .split: return FormulaSignature([text, FormulaParameter("separator", .text)], .list)
    case .join: return FormulaSignature([list, FormulaParameter("separator", .text, optional: true)], .text)
    case .substring: return FormulaSignature([text, FormulaParameter("start", .wholeNumber), FormulaParameter("end", .wholeNumber, optional: true)], .text)
    case .repeat: return FormulaSignature([text, FormulaParameter("times", .wholeNumber)], .text)
    case .test: return FormulaSignature([text, FormulaParameter("pattern", .pattern)], .flag)
    case .match: return FormulaSignature([text, FormulaParameter("pattern", .pattern)], .list)
    case .toNumber: return one("value", .numberSource, .number)
    case .round: return FormulaSignature([FormulaParameter("number", .number), FormulaParameter("places", .wholeNumber, optional: true)], .number)
    case .floor, .ceil, .abs, .sign, .sqrt: return one("number", .number, .number)
    case .min, .max: return FormulaSignature([FormulaParameter("values", .numbersOrDates)], repeated: 0..<1, .unknown)
    case .sum, .mean, .median: return FormulaSignature([FormulaParameter("numbers", .numbers)], repeated: 0..<1, .number)
    case .pow: return FormulaSignature([FormulaParameter("base", .number), FormulaParameter("exponent", .number)], .number)
    case .mod: return FormulaSignature([FormulaParameter("number", .number), FormulaParameter("divisor", .number)], .number)
    case .now, .today: return FormulaSignature([], .date)
    case .dateAdd, .dateSubtract: return FormulaSignature([date, FormulaParameter("amount", .wholeNumber), FormulaParameter("unit", .unit)], .date)
    case .dateBetween: return FormulaSignature([date, FormulaParameter("earlier", .date), FormulaParameter("unit", .unit)], .number)
    case .dateStart, .dateEnd: return FormulaSignature([date], .date)
    case .dateRange: return FormulaSignature([FormulaParameter("start", .date), FormulaParameter("end", .date)], .date)
    case .year, .month, .day, .weekday, .week, .hour, .minute: return FormulaSignature([date], .number)
    case .formatDate:
      return FormulaSignature(
        [date, FormulaParameter("pattern", .text), FormulaParameter("months", .list, optional: true), FormulaParameter("weekdays", .list, optional: true)], .text)
    case .parseDate: return FormulaSignature([text], .date)
    case .first, .last: return FormulaSignature([list], .unknown)
    case .at: return FormulaSignature([list, FormulaParameter("index", .wholeNumber)], .unknown)
    case .slice: return FormulaSignature([list, FormulaParameter("start", .wholeNumber), FormulaParameter("end", .wholeNumber, optional: true)], .list)
    case .sort: return FormulaSignature([list, FormulaParameter("key", .eachItem, optional: true)], .list)
    case .reverse, .unique, .flat: return FormulaSignature([list], .list)
    case .count: return FormulaSignature([list, FormulaParameter("condition", .eachItemFlag, optional: true)], .number)
    case .filter: return FormulaSignature([list, FormulaParameter("condition", .eachItemFlag)], .list)
    case .map: return FormulaSignature([list, FormulaParameter("result", .eachItem)], .list)
    case .some, .every: return FormulaSignature([list, FormulaParameter("condition", .eachItemFlag)], .flag)
    case .find: return FormulaSignature([list, FormulaParameter("condition", .eachItemFlag)], .unknown)
    case .includes: return FormulaSignature([list, FormulaParameter("value", .any)], .flag)
    case .concat: return FormulaSignature([FormulaParameter("lists", .list)], repeated: 0..<1, .list)
    case .name: return one("page", .named, .text)
    case .id: return one("page", .page, .text)
    }
  }
}
