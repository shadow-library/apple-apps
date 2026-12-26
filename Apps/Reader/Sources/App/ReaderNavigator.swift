import Foundation
import Observation
import ReaderCore
import SwiftUI

enum ReaderSection: String, CaseIterable, Identifiable {
  case library
  case updates
  case browse
  case search
  case settings

  /// The tab bar's sections; Updates opens from the Library's bell there, and has its own row in the sidebar.
  static let tabs: [ReaderSection] = [.library, .browse, .search, .settings]

  var id: String { rawValue }

  var title: LocalizedStringResource {
    switch self {
    case .library: LocalizedStringResource("Library", table: "App")
    case .updates: LocalizedStringResource("Updates", table: "App")
    case .browse: LocalizedStringResource("Browse", table: "App")
    case .search: LocalizedStringResource("Search", table: "App")
    case .settings: LocalizedStringResource("Settings", table: "App")
    }
  }

  var systemImage: String {
    switch self {
    case .library: "books.vertical"
    case .updates: "bell"
    case .browse: "square.grid.2x2"
    case .search: "magnifyingglass"
    case .settings: "gearshape"
    }
  }
}

enum ReaderLayout: Equatable {
  case tabs
  case columns

  init(sizeClass: UserInterfaceSizeClass?) {
    self = sizeClass == .compact ? .tabs : .columns
  }
}

enum ReaderAppRoute: Hashable {
  case updates
}

@MainActor
@Observable
final class ReaderNavigator {
  var layout = ReaderLayout.tabs
  var section = ReaderSection.library {
    didSet { if section != oldValue { detailPath = NavigationPath() } }
  }
  var libraryPath = NavigationPath()
  var browsePath = NavigationPath()
  var searchPath = NavigationPath()
  var settingsPath = NavigationPath()
  var detailPath = NavigationPath()
  var browseSource: UUID?
  var readerRequest: ReaderRequest?
  @ObservationIgnored var importNovel: () -> Void = {}

  var tab: ReaderSection {
    get { ReaderSection.tabs.contains(section) ? section : .library }
    set { section = newValue }
  }

  func show(_ section: ReaderSection) {
    guard layout == .tabs, section == .updates else {
      self.section = section
      return
    }
    self.section = .library
    libraryPath = NavigationPath([ReaderAppRoute.updates])
  }

  func browse(source: UUID?) {
    browseSource = source
    show(.browse)
    path = NavigationPath()
  }

  func openReader(_ novel: NovelID, at anchor: ReadingAnchor?, highlighting words: String? = nil) {
    readerRequest = ReaderRequest(novel: novel, anchor: anchor, highlight: words)
  }

  /// Opens a page from a section's first screen, which in columns stays beside it and so replaces the page shown before.
  func open(_ route: some Hashable) {
    if layout == .columns { path = NavigationPath() }
    path.append(route)
  }

  func push(_ route: some Hashable) {
    path.append(route)
  }

  func openImported(_ novel: NovelID) {
    if section == .settings { section = .library }
    open(LibraryRoute.novel(novel))
  }

  func openSource(_ source: UUID) {
    section = .settings
    path = NavigationPath([SettingsRoute.sources, .source(source)])
  }

  private var path: NavigationPath {
    get {
      switch (layout, tab) {
      case (.columns, _): detailPath
      case (.tabs, .library), (.tabs, .updates): libraryPath
      case (.tabs, .browse): browsePath
      case (.tabs, .search): searchPath
      case (.tabs, .settings): settingsPath
      }
    }
    set {
      switch (layout, tab) {
      case (.columns, _): detailPath = newValue
      case (.tabs, .library), (.tabs, .updates): libraryPath = newValue
      case (.tabs, .browse): browsePath = newValue
      case (.tabs, .search): searchPath = newValue
      case (.tabs, .settings): settingsPath = newValue
      }
    }
  }
}

extension FocusedValues {
  @Entry var readerNavigator: ReaderNavigator?
}
