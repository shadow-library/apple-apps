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
    browsePath = NavigationPath()
    show(.browse)
  }

  func openReader(_ novel: NovelID, at anchor: ReadingAnchor?) {
    readerRequest = ReaderRequest(novel: novel, anchor: anchor)
  }

  func openLibraryNovel(_ novel: NovelID) {
    push(LibraryRoute.novel(novel))
  }

  func openCatalogNovel(source: UUID, novel: NovelID) {
    push(BrowseRoute.novel(source: source, novel: novel))
  }

  func showLibrary(_ route: LibraryRoute) {
    switch layout {
    case .tabs: libraryPath.append(route)
    case .columns: detailPath = NavigationPath([route])
    }
  }

  private func push(_ route: some Hashable) {
    switch layout {
    case .columns:
      detailPath.append(route)
    case .tabs:
      switch tab {
      case .library, .updates, .settings:
        section = .library
        libraryPath.append(route)
      case .browse: browsePath.append(route)
      case .search: searchPath.append(route)
      }
    }
  }
}

extension FocusedValues {
  @Entry var readerNavigator: ReaderNavigator?
}
