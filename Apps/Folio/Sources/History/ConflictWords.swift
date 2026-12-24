import FolioCore
import Foundation

/// Which text a conflict is about. A block without a line of its own can only have lost its caption, and a table's row one of its cells.
nonisolated enum ConflictSubject: Equatable {
  case text(BlockType?)
  case caption(BlockType)
  case cell

  init(_ item: ConflictItem) {
    guard let type = item.type?.known, !type.hasText else {
      self = .text(item.type?.known)
      return
    }
    self = type == .tableRow ? .cell : .caption(type)
  }

  var title: String {
    switch self {
    case .text(let type): HistoryWords.name(of: type ?? .paragraph)
    case .caption(let type): String(localized: "Caption of: \(HistoryWords.name(of: type))", table: "History")
    case .cell: String(localized: "Table cell", table: "History")
    }
  }

  /// What happened, in one sentence.
  func explanation(isRemoved: Bool) -> LocalizedStringResource {
    guard !isRemoved else {
      return LocalizedStringResource("This text lost against a change on another device, and its block is no longer on the page.", table: "History")
    }
    return switch self {
    case .text: LocalizedStringResource("Two devices changed this text before they synced. One of the two is on the page, and the other was kept for you.", table: "History")
    case .caption:
      LocalizedStringResource("Two devices changed this caption before they synced. One of the two is on the page, and the other was kept for you.", table: "History")
    case .cell: LocalizedStringResource("Two devices changed this cell before they synced. One of the two is on the page, and the other was kept for you.", table: "History")
    }
  }
}

/// The words on a choice and what is said once it is made.
nonisolated extension ConflictChoice {
  /// With the block gone, putting the text back is the same as keeping both.
  static func choices(isRemoved: Bool) -> [ConflictChoice] { isRemoved ? [.keepCurrent, .useKept] : allCases }

  func title(isRemoved: Bool) -> LocalizedStringResource {
    switch self {
    case .keepCurrent:
      isRemoved ? LocalizedStringResource("Leave It Removed", table: "History") : LocalizedStringResource("Keep Current", table: "History")
    case .useKept: isRemoved ? LocalizedStringResource("Put It Back", table: "History") : LocalizedStringResource("Use the Other", table: "History")
    case .keepBoth: LocalizedStringResource("Keep Both", table: "History")
    }
  }

  var titleForAll: LocalizedStringResource {
    switch self {
    case .keepCurrent: LocalizedStringResource("Keep Current for All", table: "History")
    case .useKept: LocalizedStringResource("Use the Other for All", table: "History")
    case .keepBoth: LocalizedStringResource("Keep Both for All", table: "History")
    }
  }

  func said(of count: Int) -> LocalizedStringResource {
    switch self {
    case .keepCurrent: LocalizedStringResource("\(count) texts left as they are", table: "History")
    case .useKept: LocalizedStringResource("\(count) texts brought back", table: "History")
    case .keepBoth: LocalizedStringResource("\(count) texts added below the current ones", table: "History")
    }
  }
}

/// The conflicts of one page, the page with the newest first.
nonisolated struct ConflictGroup: Identifiable, Equatable {
  let page: PageID
  let title: String
  let icon: PageIcon?
  let items: [ConflictItem]

  var id: PageID { page }

  /// `items` come newest first and stay so.
  static func groups(of items: [ConflictItem]) -> [ConflictGroup] {
    var order = [PageID]()
    var held = [PageID: [ConflictItem]]()
    for item in items {
      if held[item.page] == nil { order.append(item.page) }
      held[item.page, default: []].append(item)
    }
    return order.compactMap { page in
      guard let items = held[page], let first = items.first else { return nil }
      return ConflictGroup(page: page, title: first.pageTitle, icon: first.pageIcon, items: items)
    }
  }
}
