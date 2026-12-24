import ShadowStore

public enum FolioKind: String, CaseIterable, Hashable, Sendable {
  case page = "fo_page"
  case block = "fo_block"
  case tag = "fo_tag"
  case pageTag = "fo_page_tag"
  case property = "fo_property"
  case option = "fo_option"
  case cell = "fo_cell"
  case view = "fo_view"
  case template = "fo_template"
  case version = "fo_version"
  case conflict = "fo_conflict"
  case settings = "fo_settings"

  public init?(_ kind: EntityKind) {
    self.init(rawValue: kind.rawValue)
  }

  public var entityKind: EntityKind {
    guard let kind = EntityKind(rawValue) else { preconditionFailure("\(rawValue) is a valid entity kind") }
    return kind
  }
}
