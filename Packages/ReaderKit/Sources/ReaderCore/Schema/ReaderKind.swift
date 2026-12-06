import ShadowStore

public enum ReaderStoreKind: String, CaseIterable, Sendable {
  case main
  case content

  public var kinds: [ReaderKind] {
    ReaderKind.allCases.filter { $0.store == self }
  }

  public var registry: SchemaRegistry {
    switch self {
    case .main: ReaderSchema.registry
    case .content: ReaderContentSchema.registry
    }
  }
}

public enum ReaderKind: String, CaseIterable, Sendable {
  case work = "rd_work"
  case progress = "rd_progress"
  case status = "rd_status"
  case shelf = "rd_shelf"
  case bookmark = "rd_bookmark"
  case source = "rd_source"
  case settings = "rd_settings"
  case book = "rd_book"
  case chapter = "rd_chapter"
  case image = "rd_image"

  public var store: ReaderStoreKind {
    switch self {
    case .work, .progress, .status, .shelf, .bookmark, .source, .settings: .main
    case .book, .chapter, .image: .content
    }
  }

  public var entityKind: EntityKind {
    guard let kind = EntityKind(rawValue) else { preconditionFailure("\(rawValue) is a valid entity kind") }
    return kind
  }

  public init?(_ kind: EntityKind) {
    guard let match = Self.allCases.first(where: { $0.rawValue.utf8.elementsEqual(kind.rawValue.utf8) }) else { return nil }
    self = match
  }
}
