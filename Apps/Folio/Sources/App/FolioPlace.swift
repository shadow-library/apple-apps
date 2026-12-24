import FolioCore
import Foundation

/// Everywhere a window can be. It reads and writes itself as text, which is how a window finds its way back after a relaunch.
nonisolated enum FolioPlace: Hashable, Codable {
  case home
  case page(PageID)
  case tag(TagID)
  case search
  case templates
  case template(TemplateID)
  case conflicts
  case trash
  case settings
  case settingsPage(SettingsPage)

  /// Where each window's scene keeps the place it shows.
  static let storageKey = "com.shadow.apps.folio.window.place"
  private static let separator: Character = "/"

  var text: String {
    switch self {
    case .home: "home"
    case .page(let id): "page/\(id.text)"
    case .tag(let id): "tag/\(id.text)"
    case .search: "search"
    case .templates: "templates"
    case .template(let id): "template/\(id.text)"
    case .conflicts: "conflicts"
    case .trash: "trash"
    case .settings: "settings"
    case .settingsPage(let page): "settings/\(page.rawValue)"
    }
  }

  init?(text: String) {
    let parts = text.split(separator: Self.separator, maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
    let id = parts.count == 2 ? parts[1] : nil
    switch (parts.first, id) {
    case ("home", nil): self = .home
    case ("search", nil): self = .search
    case ("templates", nil): self = .templates
    case ("conflicts", nil): self = .conflicts
    case ("trash", nil): self = .trash
    case ("settings", nil): self = .settings
    case ("settings", let id?):
      guard let page = SettingsPage(rawValue: id) else { return nil }
      self = .settingsPage(page)
    case ("page", let id?):
      guard let page = PageID(id) else { return nil }
      self = .page(page)
    case ("tag", let id?):
      guard let tag = TagID(id) else { return nil }
      self = .tag(tag)
    case ("template", let id?):
      guard let template = TemplateID(id) else { return nil }
      self = .template(template)
    default: return nil
    }
  }

  init(from decoder: any Decoder) throws {
    let text = try decoder.singleValueContainer().decode(String.self)
    guard let place = FolioPlace(text: text) else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "\(text) is no place")) }
    self = place
  }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(text)
  }

  var page: PageID? {
    guard case .page(let id) = self else { return nil }
    return id
  }
}

/// The tabs of a compact window. Whatever else there is opens above one of them.
nonisolated enum FolioTab: String, CaseIterable, Identifiable {
  case workspace, search, templates, settings

  var id: Self { self }

  var root: FolioPlace {
    switch self {
    case .workspace: .home
    case .search: .search
    case .templates: .templates
    case .settings: .settings
    }
  }

  init(of place: FolioPlace) {
    self =
      switch place {
      case .home, .page, .tag, .conflicts, .trash: .workspace
      case .search: .search
      case .templates, .template: .templates
      case .settings, .settingsPage: .settings
      }
  }

  var title: LocalizedStringResource {
    switch self {
    case .workspace: LocalizedStringResource("Workspace", table: "App")
    case .search: LocalizedStringResource("Search", table: "App")
    case .templates: LocalizedStringResource("Templates", table: "App")
    case .settings: LocalizedStringResource("Settings", table: "App")
    }
  }

  var systemImage: String {
    switch self {
    case .workspace: "square.stack"
    case .search: "magnifyingglass"
    case .templates: "square.on.square.dashed"
    case .settings: "gearshape"
    }
  }
}
