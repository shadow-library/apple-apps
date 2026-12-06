public enum ReadingStatus: Codable, Equatable, Hashable, Sendable {
  case ongoing
  case completed
  case hiatus
  case unknown(String)

  public init(rawValue: String) {
    switch rawValue {
    case "ongoing": self = .ongoing
    case "completed": self = .completed
    case "hiatus": self = .hiatus
    default: self = .unknown(rawValue)
    }
  }

  public var rawValue: String {
    switch self {
    case .ongoing: "ongoing"
    case .completed: "completed"
    case .hiatus: "hiatus"
    case .unknown(let value): value
    }
  }

  public init(from decoder: any Decoder) throws {
    self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(rawValue)
  }
}

public enum ReadingKind: Codable, Equatable, Hashable, Sendable {
  case text
  case comic
  case unknown(String)

  public init(rawValue: String) {
    switch rawValue {
    case "text": self = .text
    case "comic": self = .comic
    default: self = .unknown(rawValue)
    }
  }

  public var rawValue: String {
    switch self {
    case .text: "text"
    case .comic: "comic"
    case .unknown(let value): value
    }
  }

  public init(from decoder: any Decoder) throws {
    self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(rawValue)
  }
}

public enum ReadingDirection: Codable, Equatable, Hashable, Sendable {
  case ltr
  case rtl
  case unknown(String)

  public init(rawValue: String) {
    switch rawValue {
    case "ltr": self = .ltr
    case "rtl": self = .rtl
    default: self = .unknown(rawValue)
    }
  }

  public var rawValue: String {
    switch self {
    case .ltr: "ltr"
    case .rtl: "rtl"
    case .unknown(let value): value
    }
  }

  public init(from decoder: any Decoder) throws {
    self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(rawValue)
  }
}
