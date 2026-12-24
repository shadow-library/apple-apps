import ShadowCore

/// What a field's values are made of, whatever its type, which decides the operators it is filtered by and how it is aligned.
public enum ValueShape: String, CaseIterable, Hashable, Sendable {
  case text
  case number
  case flag
  case date
  case options
  case pages
  case tags
  case files
  case list
  /// Known only from the values, as with a formula that gives none yet.
  case unknown
}

extension ComputedValue {
  /// Nil for an empty value and an error.
  public var shape: ValueShape? {
    switch self {
    case .empty, .error: nil
    case .text: .text
    case .number: .number
    case .flag: .flag
    case .date: .date
    case .options: .options
    case .pages: .pages
    case .tags: .tags
    case .files: .files
    case .list: .list
    }
  }
}

extension PropertyType {
  public var shape: ValueShape {
    switch self {
    case .text, .url, .email, .phone: .text
    case .number: .number
    case .select, .multiSelect, .status: .options
    case .date, .createdTime, .editedTime: .date
    case .checkbox: .flag
    case .files: .files
    case .relation: .pages
    case .rollup, .formula: .unknown
    }
  }
}

extension RollupFunction {
  public var isPercent: Bool {
    switch self {
    case .percentEmpty, .percentFilled, .percentChecked: true
    default: false
    }
  }

  var isCount: Bool {
    switch self {
    case .countAll, .countValues, .countUnique, .countEmpty: true
    default: false
    }
  }

  func shape(over field: ValueShape) -> ValueShape {
    switch self {
    case .showAll, .showUnique: .list
    case .countAll, .countValues, .countUnique, .countEmpty, .percentEmpty, .percentFilled, .percentChecked, .sum, .average, .median, .range: .number
    case .earliest, .latest: .date
    case .minimum, .maximum:
      switch field {
      case .date: .date
      // Only the values say whether a formula or another rollup gives numbers or dates.
      case .unknown, .list: .unknown
      default: .number
      }
    }
  }

  /// The functions worth offering for values of a shape, in the order a menu lists them.
  public static func offered(for shape: ValueShape) -> [RollupFunction] {
    let counts: [RollupFunction] = [.countAll, .countValues, .countUnique, .countEmpty, .percentEmpty, .percentFilled]
    switch shape {
    case .number: return counts + [.sum, .average, .median, .minimum, .maximum, .range]
    case .date: return counts + [.earliest, .latest, .range]
    case .flag: return [.countAll, .percentChecked]
    case .list, .unknown: return counts + [.sum, .average, .median, .minimum, .maximum, .range, .earliest, .latest]
    case .text, .options, .pages, .tags, .files: return counts
    }
  }
}

/// How a number reads: its style, its digits after the point and its currency.
public struct NumberFormat: Hashable, Sendable {
  public static let plain = NumberFormat()

  public var style: NumberStyle
  /// Nil shows as many as the number has.
  public var decimals: Int?
  public var currency: String?

  public init(_ style: NumberStyle = .plain, decimals: Int? = nil, currency: String? = nil) {
    self.style = style
    self.decimals = decimals
    self.currency = currency
  }

  public init(_ config: PropertyConfig) {
    self.init(config.numberStyle, decimals: config.decimals, currency: config.currency)
  }
}

/// A column of a database as one view shows it.
public struct DatabaseField: Sendable, Equatable, Identifiable {
  public enum Form: Hashable, Sendable {
    case title
    case tags
    case type(PropertyType)
    /// A type of a newer build, by its name.
    case unsupported(String)

    public var type: PropertyType? {
      guard case .type(let type) = self else { return nil }
      return type
    }
  }

  public let key: FieldKey
  /// Empty for a field every row has, which the app names.
  public let name: String
  public let form: Form
  public let config: PropertyConfig
  public let shape: ValueShape
  public var isVisible: Bool
  public var width: Int

  public var id: FieldKey { key }

  /// Whether the owner types its values.
  public var isEditable: Bool {
    switch form {
    case .title, .tags: true
    case .type(let type): !type.isComputed
    case .unsupported: false
    }
  }

  /// Whether rows can be grouped by it. Each title and each list of files would be a group of its own, which no other row could be put into.
  public var isGroupable: Bool { form != .title && ![.files, .unknown].contains(shape) }

  public var numberFormat: NumberFormat {
    guard form == .type(.rollup) else { return NumberFormat(config) }
    if config.rollupFunction.isPercent { return NumberFormat(.percent, decimals: config.decimals) }
    return config.rollupFunction.isCount ? .plain : NumberFormat(config)
  }

  /// How a calculation at the foot of the column reads.
  public func numberFormat(of calculation: RollupFunction) -> NumberFormat {
    if calculation.isPercent { return NumberFormat(.percent) }
    return calculation.isCount ? .plain : numberFormat
  }

  init(_ key: FieldKey, isVisible: Bool = true, width: Int? = nil) {
    let form: Form =
      switch key {
      case .title, .property: .title
      case .tags: .tags
      case .created: .type(.createdTime)
      case .edited: .type(.editedTime)
      case .unknown: .unsupported(key.text)
      }
    self.init(key, name: "", form: form, config: PropertyConfig(), shape: Self.shape(of: form), isVisible: isVisible, width: width)
  }

  init(_ property: PropertyRecord, shape: ValueShape? = nil, isVisible: Bool = true, width: Int? = nil) {
    let form = property.type.known.map(Form.type) ?? .unsupported(property.type.rawValue)
    self.init(.property(property.id), name: property.name, form: form, config: property.config, shape: shape ?? Self.shape(of: form), isVisible: isVisible, width: width)
  }

  init(_ key: FieldKey, name: String, form: Form, config: PropertyConfig, shape: ValueShape, isVisible: Bool, width: Int?) {
    self.key = key
    self.name = name
    self.form = form
    self.config = config
    self.shape = shape
    self.isVisible = isVisible
    self.width = width ?? ViewDefaults.width(of: form)
  }

  private static func shape(of form: Form) -> ValueShape {
    switch form {
    case .title: .text
    case .tags: .tags
    case .type(let type): type.shape
    case .unsupported: .unknown
    }
  }
}
