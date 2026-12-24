import FolioCore
import Foundation
import Observation
import ShadowAppShell
import ShadowDesignSystem

/// One window's search: the words, the choices beside them and what was found, kept while the window shows other places.
@MainActor
@Observable
final class SearchModel {
  nonisolated struct Request: Equatable {
    var text: String
    var choices: SearchChoices
    /// The names of the tags among the choices.
    var tags: [String]
    var today: CivilDate

    var query: SearchQuery { choices.query(text, tags: tags, today: today, in: .current) }
  }

  enum Outcome: Equatable {
    /// Nothing is asked for.
    case idle
    /// The first answer is on its way.
    case searching
    case found
    case failed(PresentedError)
  }

  enum More: Equatable {
    case none, loading
    case failed(PresentedError)
  }

  /// Where the next results begin, and in which answer. The same search answered again may leave them at the same place, and they are still to be fetched.
  nonisolated struct NextPage: Equatable {
    let answer: Int
    let offset: Int
  }

  nonisolated static let pageSize = 50
  nonisolated static let largestPage = 200
  private nonisolated static let typingPause = Duration.milliseconds(150)

  var text = ""
  var choices = SearchChoices()
  private(set) var outcome = Outcome.idle
  /// Set while a newer answer is on its way and the last one still shows.
  private(set) var isWorking = false
  private(set) var hits: [SearchHit] = []
  private(set) var total = 0
  private(set) var isPartial = false
  /// Where the next page of results begins.
  private(set) var next: Int?
  private(set) var more = More.none
  /// Rises whenever other results show, so that a page of the earlier ones is not added to them.
  private var answers = 0
  /// The result the arrow keys stand on; nil until they are used.
  private(set) var selection: String?
  /// The last `FolioNavigator.searchRequests` this search put the caret in its field for.
  @ObservationIgnored var answeredRequests = 0
  @ObservationIgnored private var answered: Request?
  @ObservationIgnored private var run = 0

  var nextPage: NextPage? { next.map { NextPage(answer: answers, offset: $0) } }

  /// Answers a request, or one asked again after a page was opened and changed, which keeps as many results as were shown.
  func answer(_ request: Request, in workspace: FolioWorkspace) async {
    run += 1
    let run = run
    let query = request.query
    guard !query.isEmpty else { return clear() }
    switch outcome {
    case .idle, .failed: outcome = .searching
    case .searching, .found: break
    }
    isWorking = true
    defer { if run == self.run { isWorking = false } }
    do {
      if request.text != answered?.text { try await Task.sleep(for: Self.typingPause) }
      let wanted = request == answered ? max(hits.count, Self.pageSize) : Self.pageSize
      let found = try await Self.search(query, in: request.choices.scope, for: wanted, of: workspace)
      guard run == self.run, !Task.isCancelled else { return }
      show(found, for: request)
    } catch {
      guard run == self.run, !Self.isCancellation(error) else { return }
      answers += 1
      answered = nil
      hits = []
      selection = nil
      outcome = .failed(FolioErrors.presented(error))
    }
  }

  func loadMore(in workspace: FolioWorkspace) async {
    guard let next, let answered, more != .loading else { return }
    let answers = answers
    more = .loading
    do {
      let found = try await WorkspaceSearch(workspace).search(answered.query, in: answered.choices.scope, offset: next, limit: Self.pageSize)
      guard answers == self.answers else { return }
      let known = Set(hits.map(\.id))
      hits += found.hits.filter { !known.contains($0.id) }
      self.next = found.nextOffset
      more = .none
    } catch {
      guard answers == self.answers else { return }
      more = Self.isCancellation(error) ? .none : .failed(FolioErrors.presented(error))
    }
  }

  /// What the results show of a page that its own menu can change.
  private nonisolated struct Shown: Equatable {
    let page: PageSummary?
    let container: PageContainer?
    let isFavorite: Bool
    let isLive: Bool

    init(_ id: PageID, in reads: IndexReads) throws {
      let record = try reads.page(id)
      page = record.map(PageSummary.init)
      container = record?.place.container
      isFavorite = record?.favorite != nil
      isLive = try reads.isLive(id)
    }
  }

  /// Calls `onChange` whenever a page that was found is renamed, moved, put in the trash or taken out of it, so that the search is asked again. What is typed in
  /// one is left for the next search, since asking after every word would keep the results moving.
  func followHits(in workspace: FolioWorkspace, onChange: () -> Void) async {
    let ids = hits.map(\.id)
    guard !ids.isEmpty else { return }
    let shown = workspace.observe([.page]) { reads in try ids.map { try Shown($0, in: reads) } }
    do {
      for try await _ in shown.dropFirst() { onChange() }
    } catch {
      // The next search says what is wrong.
    }
  }

  /// What Return opens.
  var target: SearchTarget? { selection.flatMap { id in SearchTarget.all(in: hits).first { $0.id == id } } }

  func moveSelection(by step: Int) {
    let ids = SearchTarget.all(in: hits).map(\.id)
    guard !ids.isEmpty else { return }
    guard let selection, let index = ids.firstIndex(of: selection) else {
      self.selection = step > 0 ? ids.first : ids.last
      return
    }
    self.selection = ids[min(max(index + step, 0), ids.count - 1)]
  }

  func deselect() { selection = nil }

  private func show(_ found: Found, for request: Request) {
    let isSame = request == answered
    answers += 1
    answered = request
    if hits != found.hits { hits = found.hits }
    total = found.total
    isPartial = found.isPartial
    next = found.next
    more = .none
    outcome = .found
    if !isSame || target == nil { selection = nil }
  }

  private func clear() {
    answers += 1
    answered = nil
    hits = []
    total = 0
    isPartial = false
    next = nil
    more = .none
    selection = nil
    outcome = .idle
    isWorking = false
  }

  private struct Found {
    var hits: [SearchHit]
    var total: Int
    var next: Int?
    var isPartial: Bool

    init(_ results: SearchResults) {
      hits = results.hits
      total = results.total
      next = results.nextOffset
      isPartial = results.isPartial
    }
  }

  /// As many results as asked for, in as many pages as the core gives them.
  private static func search(_ query: SearchQuery, in scope: SearchScope, for wanted: Int, of workspace: FolioWorkspace) async throws -> Found {
    let search = WorkspaceSearch(workspace)
    var found = Found(try await search.search(query, in: scope, limit: min(wanted, largestPage)))
    while found.hits.count < wanted, let next = found.next {
      var part = Found(try await search.search(query, in: scope, offset: next, limit: min(wanted - found.hits.count, largestPage)))
      part.hits = found.hits + part.hits
      found = part
    }
    return found
  }

  private static func isCancellation(_ error: any Error) -> Bool { error is CancellationError || (error as? FolioError)?.reason == .searchCancelled || Task.isCancelled }
}
