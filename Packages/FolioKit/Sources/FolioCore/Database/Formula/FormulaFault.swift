import ShadowCore

/// Everything that can be wrong with a formula, in its text or in a value it works out. The raw values are codes: the app words each of them, and
/// `ComputedValue.error` carries one.
public enum FormulaFault: String, CaseIterable, Hashable, Sendable {
  case tooLong = "folio.formula.too_long"
  case tooDeep = "folio.formula.too_deep"
  case unexpectedCharacter = "folio.formula.unexpected_character"
  case unexpectedToken = "folio.formula.unexpected_token"
  case unexpectedEnd = "folio.formula.unexpected_end"
  case openText = "folio.formula.open_text"
  case openComment = "folio.formula.open_comment"
  case unknownEscape = "folio.formula.unknown_escape"
  case invalidNumber = "folio.formula.invalid_number"
  case chainedComparison = "folio.formula.chained_comparison"
  case expectsName = "folio.formula.expects_name"
  case expectsPropertyName = "folio.formula.expects_property_name"

  case unknownFunction = "folio.formula.unknown_function"
  case wrongArgumentCount = "folio.formula.wrong_argument_count"
  case unknownName = "folio.formula.unknown_name"
  case unknownProperty = "folio.formula.unknown_property"
  case ambiguousProperty = "folio.formula.ambiguous_property"
  case loop = "folio.value.loop"
  case absentProperty = "folio.value.absent_property"

  case expectsNumber = "folio.formula.expects_number"
  case expectsWholeNumber = "folio.formula.expects_whole_number"
  case expectsText = "folio.formula.expects_text"
  case expectsFlag = "folio.formula.expects_flag"
  case expectsDate = "folio.formula.expects_date"
  case expectsList = "folio.formula.expects_list"
  case expectsPage = "folio.formula.expects_page"
  case notComparable = "folio.formula.not_comparable"
  case notANumber = "folio.formula.not_a_number"
  case notADate = "folio.formula.not_a_date"
  case unknownUnit = "folio.formula.unknown_unit"
  case argumentOutOfRange = "folio.formula.argument_out_of_range"
  case divisionByZero = "folio.formula.division_by_zero"
  case numberTooLarge = "folio.formula.number_too_large"
  case noRealResult = "folio.formula.no_real_result"
  case dateOutOfRange = "folio.formula.date_out_of_range"
  case rangeReversed = "folio.formula.range_reversed"
  case tooLarge = "folio.formula.too_large"
  case tooManySteps = "folio.formula.too_many_steps"

  /// Whether every row would show an error, so that such a formula is not saved. The others depend on the row, or go away when a property comes back.
  public var isBlocking: Bool {
    switch self {
    case .tooLong, .tooDeep, .unexpectedCharacter, .unexpectedToken, .unexpectedEnd, .openText, .openComment, .unknownEscape, .invalidNumber, .chainedComparison, .expectsName,
      .expectsPropertyName, .unknownFunction, .wrongArgumentCount, .unknownName, .unknownProperty, .ambiguousProperty, .loop:
      true
    default: false
    }
  }
}

/// A fault with its place in the text that was checked.
public struct FormulaIssue: Hashable, Sendable {
  public let fault: FormulaFault
  /// The text at fault, shortened when it is long; empty at the end of the formula.
  public let token: String
  /// UTF-16 offsets, the unit text views select in. Empty at the end of the formula.
  public let range: Range<Int>

  init(_ fault: FormulaFault, _ range: Range<Int>, in source: String) {
    self.fault = fault
    self.range = range
    token = FormulaSource.excerpt(range, of: source)
  }
}

public struct FormulaSyntaxError: ShadowError, Hashable {
  public let issue: FormulaIssue

  public var code: String { issue.fault.rawValue }
  public var token: String { issue.token }
  public var range: Range<Int> { issue.range }
  public var errorDescription: String? { "The formula cannot be read at \(range.lowerBound): \(issue.fault)." }
}

/// Why a value cannot be worked out: a fault of the formula, or the code of an error it read.
struct FormulaFailure: Error {
  let code: String

  init(_ fault: FormulaFault) { code = fault.rawValue }
  init(code: String) { self.code = code }
}

/// Keeps a formula from ever hanging, whatever it says and whatever it reads.
public enum FormulaLimits {
  /// UTF-16 units of a formula's text.
  public static let length = 10_000
  /// How deep calls, lists, brackets and method calls nest.
  public static let depth = 40
  /// Parts of a formula worked out for one row, a part that goes through a long text or list counting for more.
  public static let steps = 100_000
  /// Bytes of a text a formula puts together.
  public static let textBytes = 100_000
  /// Items of a list, those of the lists in it included.
  public static let listItems = 20_000
  /// Bytes of all texts in a list.
  public static let listBytes = 1_000_000
  /// How deep lists nest in one another.
  public static let listLevels = 8
}

enum FormulaSource {
  private static let excerptLength = 40

  static func text(_ range: Range<Int>, of source: String) -> String {
    let units = source.utf16
    guard let start = units.index(units.startIndex, offsetBy: range.lowerBound, limitedBy: units.endIndex),
      let end = units.index(start, offsetBy: range.count, limitedBy: units.endIndex)
    else { return "" }
    return String(source[start..<end])
  }

  static func excerpt(_ range: Range<Int>, of source: String) -> String {
    let text = text(range, of: source)
    return text.count > excerptLength ? String(text.prefix(excerptLength)) + "\u{2026}" : text
  }

  /// Puts other text in place of some ranges, which are in order and do not overlap.
  static func replacing(_ parts: [(range: Range<Int>, text: String)], in source: String) -> String {
    let units = source.utf16
    var result = ""
    var last = units.startIndex
    var offset = 0
    for part in parts {
      guard part.range.lowerBound >= offset, let start = units.index(last, offsetBy: part.range.lowerBound - offset, limitedBy: units.endIndex),
        let end = units.index(start, offsetBy: part.range.count, limitedBy: units.endIndex)
      else { continue }
      result += source[last..<start]
      result += part.text
      last = end
      offset = part.range.upperBound
    }
    return result + source[last...]
  }
}
