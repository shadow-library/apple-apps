import Foundation
import ShadowCore

/// What a row shows, sorts and filters by for one field, whether it was typed, looked up or worked out.
public indirect enum ComputedValue: Hashable, Sendable {
  case empty
  case text(String)
  case number(Decimal)
  case flag(Bool)
  case date(DateValue)
  case options([OptionID])
  case pages([PageID])
  case tags([TagID])
  case files([FileReference])
  case list([ComputedValue])
  /// A formula or rollup that cannot be worked out, with the words the cell shows.
  case error(String)

  public var isEmpty: Bool {
    switch self {
    case .empty: true
    case .text(let text): text.isEmpty
    case .options(let ids): ids.isEmpty
    case .pages(let ids): ids.isEmpty
    case .tags(let ids): ids.isEmpty
    case .files(let files): files.isEmpty
    case .list(let values): values.isEmpty
    case .number, .flag, .date, .error: false
    }
  }
}

/// What a formula reads of the row it is worked out for.
public struct FormulaRow: Sendable {
  /// The value of a field of the row; a formula that names another formula gets that one's result.
  public let value: @Sendable (FieldKey) -> ComputedValue
  public let optionName: @Sendable (OptionID) -> String?
  public let pageTitle: @Sendable (PageID) -> String?
  public let tagName: @Sendable (TagID) -> String?
  public let today: CivilDate
  /// Minutes since midnight.
  public let minute: Int

  public init(
    today: CivilDate, minute: Int, value: @escaping @Sendable (FieldKey) -> ComputedValue, optionName: @escaping @Sendable (OptionID) -> String? = { _ in nil },
    pageTitle: @escaping @Sendable (PageID) -> String? = { _ in nil }, tagName: @escaping @Sendable (TagID) -> String? = { _ in nil }
  ) {
    self.today = today
    self.minute = minute
    self.value = value
    self.optionName = optionName
    self.pageTitle = pageTitle
    self.tagName = tagName
  }
}

/// A formula's source, ready to be worked out for many rows.
public protocol CompiledFormula: Sendable {
  /// The fields it reads, for refusing a loop and for knowing when it changes.
  var references: Set<FieldKey> { get }

  func value(for row: FormulaRow) -> ComputedValue
}

/// Compiles the text `PropertyConfig.formula` holds, which names properties by id. A formula that does not compile gives an `.error` value for every row.
public typealias FormulaCompiler = @Sendable (String) -> any CompiledFormula
