import ShadowCore

/// The names are frozen: a synced property carries them.
public enum PropertyType: String, CaseIterable, Hashable, Sendable {
  case text
  case number
  case select
  case multiSelect = "multi_select"
  case status
  case date
  case checkbox
  case url
  case email
  case phone
  case files
  case relation
  case rollup
  case formula
  case createdTime = "created_time"
  case editedTime = "edited_time"

  /// Whether a row shows a value worked out from others, which the owner never types.
  public var isComputed: Bool {
    switch self {
    case .rollup, .formula, .createdTime, .editedTime: true
    default: false
    }
  }

  public var hasOptions: Bool { self == .select || self == .multiSelect || self == .status }
}

public enum StatusGroup: String, CaseIterable, Hashable, Sendable {
  case todo
  case active
  case done
}

/// A column of a database: one the owner made, or one every row has.
public enum FieldKey: Hashable, Sendable, StoredValue {
  case title
  case created
  case edited
  case tags
  case property(PropertyID)

  public init?(stored: JSONValue) {
    guard let text = stored.stringValue else { return nil }
    self.init(text)
  }

  public init?(_ text: String) {
    switch text {
    case "title": self = .title
    case "created": self = .created
    case "edited": self = .edited
    case "tags": self = .tags
    default:
      guard let id = PropertyID(text) else { return nil }
      self = .property(id)
    }
  }

  public var text: String {
    switch self {
    case .title: "title"
    case .created: "created"
    case .edited: "edited"
    case .tags: "tags"
    case .property(let id): id.text
    }
  }

  public var stored: JSONValue { .string(text) }
}

public enum NumberStyle: String, CaseIterable, Hashable, Sendable {
  case plain
  case grouped
  case percent
  case currency
}

public enum RollupFunction: String, CaseIterable, Hashable, Sendable {
  case showAll = "show_all"
  case showUnique = "show_unique"
  case countAll = "count_all"
  case countValues = "count_values"
  case countUnique = "count_unique"
  case countEmpty = "count_empty"
  case percentEmpty = "percent_empty"
  case percentFilled = "percent_filled"
  case percentChecked = "percent_checked"
  case sum
  case average
  case median
  case minimum
  case maximum
  case range
  case earliest
  case latest
}

/// What a property's type needs. Members of other types stay, so changing the type and back loses nothing.
public struct PropertyConfig: StoredObject {
  public var members: [String: JSONValue] = [:]

  public init() {}

  public var numberStyle: NumberStyle {
    get { choice("number_style", .plain) }
    set { setChoice("number_style", newValue, default: .plain) }
  }

  /// Digits after the point; nil shows the number as it was entered.
  public var decimals: Int? {
    get { value("decimals") }
    set { set("decimals", newValue.map { min(max($0, 0), 10) }) }
  }

  public var currency: String? {
    get { value("currency") }
    set { set("currency", newValue) }
  }

  /// The database a relation points into.
  public var relatedDatabase: PageID? {
    get { value("database") }
    set { set("database", newValue) }
  }

  /// Set on the far side of a two-way relation: the property whose cells hold the links. The far side stores nothing of its own.
  public var mirrors: PropertyID? {
    get { value("mirrors") }
    set { set("mirrors", newValue) }
  }

  public var limitsToOne: Bool {
    get { flag("one") }
    set { setFlag("one", newValue) }
  }

  public var rollupRelation: PropertyID? {
    get { value("rollup_relation") }
    set { set("rollup_relation", newValue) }
  }

  public var rollupField: FieldKey? {
    get { value("rollup_field") }
    set { set("rollup_field", newValue) }
  }

  public var rollupFunction: RollupFunction {
    get { choice("rollup_function", .showAll) }
    set { setChoice("rollup_function", newValue, default: .showAll) }
  }

  /// Names properties by id, as `prop("<id>")`, so that a rename never breaks it.
  public var formula: String {
    get { value("formula") ?? "" }
    set { set("formula", newValue.isEmpty ? nil : newValue) }
  }

  public var includesTime: Bool {
    get { flag("time") }
    set { setFlag("time", newValue) }
  }
}
