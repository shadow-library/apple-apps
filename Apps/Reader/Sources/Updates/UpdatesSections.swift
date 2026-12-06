import Foundation
import ReaderCore

nonisolated enum UpdatesSection: String, CaseIterable, Identifiable, Sendable {
  case available
  case notDownloaded
  case notChecked
  case localRevision
  case tooLarge
  case notInCatalog
  case sourceRemoved
  case upToDate

  var id: Self { self }

  init(_ state: UpdateItemState) {
    switch state {
    case .available, .updating: self = .available
    case .notDownloaded: self = .notDownloaded
    case .notChecked: self = .notChecked
    case .localRevision: self = .localRevision
    case .tooLarge: self = .tooLarge
    case .notInCatalog: self = .notInCatalog
    case .sourceRemoved: self = .sourceRemoved
    case .upToDate: self = .upToDate
    }
  }
}

nonisolated enum UpdateRowAction: Equatable, Sendable {
  case update
  case download
  case replace
  case unfollow
  case none

  init(_ state: UpdateItemState) {
    switch state {
    case .available: self = .update
    case .notDownloaded: self = .download
    case .localRevision: self = .replace
    case .notInCatalog, .sourceRemoved: self = .unfollow
    case .notChecked, .upToDate, .tooLarge, .updating: self = .none
    }
  }
}

nonisolated struct UpdatesGroup: Equatable, Identifiable, Sendable {
  let section: UpdatesSection
  let items: [UpdatesListItem]

  var id: UpdatesSection { section }
}

nonisolated enum UpdatesSections {
  static func groups(of list: UpdatesList) -> [UpdatesGroup] {
    let grouped = Dictionary(grouping: list.items) { UpdatesSection($0.state) }
    return UpdatesSection.allCases.compactMap { section in
      guard let items = grouped[section], !items.isEmpty else { return nil }
      return UpdatesGroup(section: section, items: items)
    }
  }

  static func failingSources(of list: UpdatesList) -> [UpdatesListSource] {
    list.sources.filter { $0.failureCode != nil }
  }

  static func newestCheck(of list: UpdatesList) -> Date? {
    list.sources.compactMap(\.checkedAt).max()
  }
}
