public enum FormulaCategory: String, CaseIterable, Hashable, Sendable {
  case values
  case operators
  case logic
  case text
  case numbers
  case dates
  case lists
  case pages
}

/// The operators in the order of their precedence, the one that binds least first; those of one `level` are worked out from left to right.
public enum FormulaOperator: String, CaseIterable, Hashable, Sendable {
  case choice
  case or
  case and
  case not
  case equal
  case notEqual
  case greater
  case greaterOrEqual
  case less
  case lessOrEqual
  case add
  case subtract
  case multiply
  case divide
  case remainder
  case negative
  case power

  /// The ways it can be written, the usual one first.
  public var symbols: [String] {
    switch self {
    case .choice: ["? :"]
    case .or: ["or", "||"]
    case .and: ["and", "&&"]
    case .not: ["not", "!"]
    case .equal: ["=="]
    case .notEqual: ["!=", "\u{2260}"]
    case .greater: [">"]
    case .greaterOrEqual: [">=", "\u{2265}"]
    case .less: ["<"]
    case .lessOrEqual: ["<=", "\u{2264}"]
    case .add: ["+"]
    case .subtract, .negative: ["-", "\u{2212}"]
    case .multiply: ["*", "\u{D7}"]
    case .divide: ["/", "\u{F7}"]
    case .remainder: ["%"]
    case .power: ["^"]
    }
  }

  public var level: Int {
    switch self {
    case .choice: 0
    case .or: 1
    case .and: 2
    case .not: 3
    case .equal, .notEqual, .greater, .greaterOrEqual, .less, .lessOrEqual: 4
    case .add, .subtract: 5
    case .multiply, .divide, .remainder: 6
    case .negative: 7
    case .power: 8
    }
  }
}

/// One thing the editor's help lists. The app words its description, keyed by `id`.
public struct FormulaCatalogEntry: Hashable, Sendable, Identifiable {
  /// `dateAdd`, `operator.add` or `value.empty`.
  public let id: String
  public let category: FormulaCategory
  /// How it is written: `dateAdd(date, amount, unit)`.
  public let usage: String
  public let example: String
  /// What the example gives, as text; nil when that depends on the row.
  public let result: String?
  public let function: FormulaFunction?
}

public enum FormulaCatalog {
  /// Everything a formula can hold, in the order the help shows it.
  public static let entries: [FormulaCatalogEntry] = values + operators + functions

  public static func entries(in category: FormulaCategory) -> [FormulaCatalogEntry] { entries.filter { $0.category == category } }

  public static func entry(for function: FormulaFunction) -> FormulaCatalogEntry? { functions.first { $0.function == function } }

  private static func value(_ id: String, _ usage: String, _ example: String, _ result: String?) -> FormulaCatalogEntry {
    FormulaCatalogEntry(id: "value." + id, category: .values, usage: usage, example: example, result: result, function: nil)
  }

  private static let values = [
    value("number", "3.5", "1.5 + 2", "3.5"), value("text", "\"\u{2026}\"", "\"Line\" + \" 1\"", "Line 1"), value("true", "true", "not true", "false"),
    value("false", "false", "false or true", "true"), value("empty", "empty", "[1, empty, 2].filter(current != empty)", "1, 2"),
    value("list", "[a, b, \u{2026}]", "[3, 1, 2].sort()", "1, 2, 3"), value("method", "value.function(\u{2026})", "\"Notes\".lower()", "notes"),
    value("current", "current", "[1, 2, 3].map(current * 10)", "10, 20, 30"), value("index", "index", "[\"a\", \"b\"].map(index)", "0, 1"),
    value("comment", "/* \u{2026} */", "2 /* boxes */ * 6", "12"),
  ]

  private static let operators = FormulaOperator.allCases.map { item in
    let (usage, example, result) = sample(of: item)
    return FormulaCatalogEntry(id: "operator." + item.rawValue, category: .operators, usage: usage, example: example, result: result, function: nil)
  }

  private static func sample(of item: FormulaOperator) -> (usage: String, example: String, result: String) {
    switch item {
    case .choice: ("condition ? value : otherwise", "3 > 2 ? \"yes\" : \"no\"", "yes")
    case .or: ("a or b", "false or true", "true")
    case .and: ("a and b", "true and false", "false")
    case .not: ("not a", "not 3 > 2", "false")
    case .equal: ("a == b", "\"a\" == \"a\"", "true")
    case .notEqual: ("a != b", "1 != 2", "true")
    case .greater: ("a > b", "3 > 2", "true")
    case .greaterOrEqual: ("a >= b", "2 >= 2", "true")
    case .less: ("a < b", "3 < 2", "false")
    case .lessOrEqual: ("a <= b", "2 <= 2", "true")
    case .add: ("a + b", "\"Week \" + (1 + 2)", "Week 3")
    case .subtract: ("a - b", "5 - 2", "3")
    case .multiply: ("a * b", "4 * 2.5", "10")
    case .divide: ("a / b", "7 / 2", "3.5")
    case .remainder: ("a % b", "7 % 3", "1")
    case .negative: ("-a", "-(2 + 3)", "-5")
    case .power: ("a ^ b", "2 ^ 10", "1024")
    }
  }

  private static let functions = FormulaFunction.allCases.map { function in
    let (category, example, result) = sample(of: function)
    let usage = "\(function.rawValue)(\(function.signature.text))"
    return FormulaCatalogEntry(id: function.rawValue, category: category, usage: usage, example: example, result: result, function: function)
  }

  private static func sample(of function: FormulaFunction) -> (category: FormulaCategory, example: String, result: String?) {
    switch function {
    case .prop: (.values, "prop(\"Price\") * 2", nil)
    case .let: (.logic, "let(total, 40 + 2, total * total)", "1764")
    case .lets: (.logic, "lets(a, 2, b, a * 3, a + b)", "8")
    case .if: (.logic, "if(5 > 3, \"more\", \"less\")", "more")
    case .ifs: (.logic, "ifs(1 > 2, \"a\", 3 > 2, \"b\", \"c\")", "b")
    case .ifError: (.logic, "ifError(1 / 0, 0)", "0")
    case .empty: (.logic, "empty(\"\")", "true")
    case .format: (.text, "format(1.50)", "1.5")
    case .length: (.text, "length(\"Folio\")", "5")
    case .contains: (.text, "contains(\"Notebook\", \"book\")", "true")
    case .startsWith: (.text, "startsWith(\"Notebook\", \"Note\")", "true")
    case .endsWith: (.text, "endsWith(\"Notebook\", \"Note\")", "false")
    case .lower: (.text, "lower(\"NOTES\")", "notes")
    case .upper: (.text, "upper(\"notes\")", "NOTES")
    case .trim: (.text, "trim(\"  notes \")", "notes")
    case .replace: (.text, "replace(\"a-b-c\", \"-\", \" \")", "a b-c")
    case .replaceAll: (.text, "replaceAll(\"a-b-c\", \"-\", \" \")", "a b c")
    case .split: (.text, "split(\"red,green\", \",\")", "red, green")
    case .join: (.text, "join([\"a\", \"b\"], \"/\")", "a/b")
    case .substring: (.text, "substring(\"Notebook\", 0, 4)", "Note")
    case .repeat: (.text, "repeat(\"ab\", 3)", "ababab")
    case .test: (.text, "test(\"Invoice 17\", \"Invoice *\")", "true")
    case .match: (.text, "match(\"Invoice 17 of May\", \"Invoice * of *\")", "17, May")
    case .toNumber: (.numbers, "toNumber(\"12.5\") * 2", "25")
    case .round: (.numbers, "round(3.14159, 2)", "3.14")
    case .floor: (.numbers, "floor(-1.5)", "-2")
    case .ceil: (.numbers, "ceil(1.2)", "2")
    case .abs: (.numbers, "abs(-3)", "3")
    case .sign: (.numbers, "sign(-3)", "-1")
    case .min: (.numbers, "min(4, 2, 8)", "2")
    case .max: (.numbers, "max([4, 2, 8])", "8")
    case .sum: (.numbers, "sum([1, 2, 3])", "6")
    case .mean: (.numbers, "mean(1, 2, 6)", "3")
    case .median: (.numbers, "median([1, 9, 4])", "4")
    case .sqrt: (.numbers, "sqrt(16)", "4")
    case .pow: (.numbers, "pow(2, 3)", "8")
    case .mod: (.numbers, "mod(-7, 3)", "2")
    case .now: (.dates, "now()", nil)
    case .today: (.dates, "today()", nil)
    case .dateAdd: (.dates, "dateAdd(parseDate(\"2026-01-31\"), 1, \"months\")", "2026-02-28")
    case .dateSubtract: (.dates, "dateSubtract(parseDate(\"2026-03-09\"), 2, \"weeks\")", "2026-02-23")
    case .dateBetween: (.dates, "dateBetween(parseDate(\"2026-03-09\"), parseDate(\"2026-03-01\"), \"days\")", "8")
    case .dateStart: (.dates, "dateStart(parseDate(\"2026-03-09 \u{2192} 2026-03-11\"))", "2026-03-09")
    case .dateEnd: (.dates, "dateEnd(parseDate(\"2026-03-09 \u{2192} 2026-03-11\"))", "2026-03-11")
    case .dateRange: (.dates, "dateRange(parseDate(\"2026-03-09\"), parseDate(\"2026-03-11\"))", "2026-03-09 \u{2192} 2026-03-11")
    case .year: (.dates, "year(parseDate(\"2026-03-09\"))", "2026")
    case .month: (.dates, "month(parseDate(\"2026-03-09\"))", "3")
    case .day: (.dates, "day(parseDate(\"2026-03-09\"))", "9")
    case .weekday: (.dates, "weekday(parseDate(\"2026-03-09\"))", "1")
    case .week: (.dates, "week(parseDate(\"2026-03-09\"))", "11")
    case .hour: (.dates, "hour(parseDate(\"2026-03-09 14:30\"))", "14")
    case .minute: (.dates, "minute(parseDate(\"2026-03-09 14:30\"))", "30")
    case .formatDate: (.dates, "formatDate(parseDate(\"2026-03-09\"), \"dddd, MMMM D\")", "Monday, March 9")
    case .parseDate: (.dates, "parseDate(\"2026-3-9 14:30\")", "2026-03-09 14:30")
    case .first: (.lists, "first([4, 5, 6])", "4")
    case .last: (.lists, "last([4, 5, 6])", "6")
    case .at: (.lists, "at([4, 5, 6], 1)", "5")
    case .slice: (.lists, "slice([4, 5, 6, 7], 1, 3)", "5, 6")
    case .sort: (.lists, "sort([\"pear\", \"fig\"], length(current))", "fig, pear")
    case .reverse: (.lists, "reverse([1, 2, 3])", "3, 2, 1")
    case .unique: (.lists, "unique([1, 2, 1])", "1, 2")
    case .count: (.lists, "count([5, 12, 20], current > 10)", "2")
    case .filter: (.lists, "filter([5, 12, 20], current > 10)", "12, 20")
    case .map: (.lists, "map([1, 2], current * 2)", "2, 4")
    case .some: (.lists, "some([1, 2], current > 1)", "true")
    case .every: (.lists, "every([1, 2], current > 1)", "false")
    case .find: (.lists, "find([5, 12, 20], current > 10)", "12")
    case .flat: (.lists, "flat([[1, 2], [3]])", "1, 2, 3")
    case .includes: (.lists, "includes([1, 2], 2)", "true")
    case .concat: (.lists, "concat([1], [2, 3])", "1, 2, 3")
    case .name: (.pages, "name(prop(\"Project\"))", nil)
    case .id: (.pages, "id(prop(\"Project\"))", nil)
    }
  }
}
