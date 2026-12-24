import FolioCore
import Foundation
import Observation

/// The filter of a view and the one on trial while they are edited. What is typed is written after a short rest, and at the latest when the panel closes.
@MainActor
@Observable
final class FilterEditing {
  enum Scope { case view, trial }

  @ObservationIgnored private let model: DatabaseModel
  private(set) var saved: FilterDraft
  private(set) var trial: FilterDraft
  @ObservationIgnored private var view: ViewID?
  /// The stored filter the draft stands for, by which a change made elsewhere is told from the draft's own.
  @ObservationIgnored private var stored: FilterNode?
  @ObservationIgnored private var pending: Set<Scope> = []
  @ObservationIgnored private var rest: Task<Void, Never>?

  init(_ model: DatabaseModel) {
    self.model = model
    view = model.view?.id
    stored = model.view?.filter
    saved = FilterDraft(model.view?.filter)
    trial = FilterDraft(model.query.quickFilter)
  }

  var firstWeekday: Int { model.firstWeekday }

  subscript(scope: Scope) -> FilterDraft { scope == .view ? saved : trial }

  /// The scope an item is in, and nil once it is gone.
  func scope(of item: UUID) -> Scope? {
    if trial[item] != nil { return .trial }
    return saved[item] == nil ? nil : .view
  }

  func condition(_ item: UUID) -> FilterCondition? {
    guard let scope = scope(of: item), case .condition(let condition)? = self[scope][item]?.content else { return nil }
    return condition
  }

  func edit(_ scope: Scope, _ change: (inout FilterDraft) -> Void) {
    var draft = self[scope]
    change(&draft)
    guard draft != self[scope] else { return }
    if scope == .view { saved = draft } else { trial = draft }
    pending.insert(scope)
    rest?.cancel()
    rest = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(400))
      guard !Task.isCancelled else { return }
      self?.flush()
    }
  }

  func set(_ operand: FilterOperand, of item: UUID) {
    guard let scope = scope(of: item) else { return }
    edit(scope) { draft in draft.update(item) { $0.operand = operand } }
  }

  func flush() {
    rest?.cancel()
    rest = nil
    if pending.remove(.trial) != nil, model.query.quickFilter != trial.node { model.query.quickFilter = trial.node }
    guard pending.remove(.view) != nil, let view else { return }
    let node = saved.node
    guard node != stored else { return }
    let before = stored
    stored = node
    model.configure { [weak self] writes in
      do {
        try await writes.setFilter(node, of: view)
      } catch {
        if let self, self.stored == node {
          self.stored = before
          self.saved = FilterDraft(before)
        }
        throw error
      }
    }
  }

  /// Takes over what changed elsewhere, but never while something typed here waits to be written.
  func follow() {
    let current = model.view
    if pending.isEmpty, view != current?.id || (stored != current?.filter && !model.isLoading) {
      view = current?.id
      stored = current?.filter
      if saved.node != stored { saved = FilterDraft(stored) }
    }
    if !pending.contains(.trial), model.query.quickFilter != trial.node { trial = FilterDraft(model.query.quickFilter) }
  }

  /// Puts the filter on trial into the view's own.
  func keepTrial() {
    let items = trial.root
    guard !items.items.isEmpty else { return }
    trial = FilterDraft()
    model.query.quickFilter = nil
    edit(.view) { draft in draft.join(items) }
    flush()
  }
}
