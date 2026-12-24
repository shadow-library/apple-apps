import FolioCore
import Foundation
import Observation
import ShadowAppShell

/// What the start page shows, each part read by itself so that one that changes does not redraw the others.
@MainActor
@Observable
final class StartPageModel {
  let opened = ReadObserver<[RecentPage]>()
  let edited = ReadObserver<[RecentPage]>()
  let recurring = ReadObserver<RecurringPages>()
  private(set) var covers: [PageID: PageCover] = [:]
  private(set) var attempt = 0
  @ObservationIgnored private let workspace: FolioWorkspace

  init(workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  func followOpened() async { await opened.run { RecentPages(workspace).observeOpened(limit: Self.cards) } }

  /// More than are shown, since those among the cards are left out.
  func followEdited() async {
    await edited.run { workspace.observe([.page, .template]) { try RecentPages.edited(limit: Self.cards + Self.rows, in: $0) } }
  }

  func followRecurring(on today: CivilDate) async {
    await recurring.run { workspace.observe([.template, .page]) { try RecurringPages.load(on: today, in: $0) } }
  }

  func followCovers(of pages: [PageID]) async {
    let covers = workspace.observe([.page]) { reads in
      try pages.reduce(into: [PageID: PageCover]()) { covers, page in covers[page] = try reads.page(page)?.cover }
    }
    // A card without its cover is still a card.
    do { for try await found in covers { self.covers = found } } catch { return }
  }

  func retry() { attempt += 1 }

  var failure: PresentedError? {
    for state in [opened.state, edited.state] { if case .failed(let error) = state { return error } }
    return nil
  }

  /// Nil until both lists are here, so that nothing jumps from one to the other. Pages opened on this device come first; a device that has opened none yet shows what
  /// was edited elsewhere.
  var recent: [RecentPage]? {
    guard let opened = opened.state.value, let edited = edited.state.value else { return nil }
    return opened.isEmpty ? Array(edited.prefix(Self.cards)) : opened
  }

  var editedElsewhere: [RecentPage] {
    guard let recent, let edited = edited.state.value else { return [] }
    let shown = Set(recent.map(\.id))
    return Array(edited.filter { !shown.contains($0.id) }.prefix(Self.rows))
  }

  func madeToday(_ today: CivilDate) -> [PageSummary] {
    (recurring.state.value?.items ?? []).filter { $0.day == today }.compactMap { $0.page.map(PageSummary.init) }
  }

  nonisolated static let cards = 8
  nonisolated static let rows = 8
}

/// The time of day as a greeting. It wishes nothing and counts nothing.
nonisolated enum Greeting {
  static func text(hour: Int) -> LocalizedStringResource {
    switch hour {
    case 5..<12: LocalizedStringResource("Good morning", table: "Workspace")
    case 12..<18: LocalizedStringResource("Good afternoon", table: "Workspace")
    default: LocalizedStringResource("Good evening", table: "Workspace")
    }
  }
}
