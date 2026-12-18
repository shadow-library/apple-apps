import AccrueCore
import Foundation
import ShadowCore
import ShadowStore

nonisolated struct VaultContents: Equatable, Sendable {
  enum Item: CaseIterable, Sendable {
    case expenses, receipts, budgets, closedPeriods, subscriptions, goals, presets, answers

    var kind: AccrueKind {
      switch self {
      case .expenses: .expense
      case .receipts: .receipt
      case .budgets: .budget
      case .closedPeriods: .periodClose
      case .subscriptions: .subscription
      case .goals: .savingsGoal
      case .presets: .expensePreset
      case .answers: .insight
      }
    }
  }

  enum Load: Equatable, Sendable {
    case loading
    case loaded(VaultContents)
    case failed
  }

  let counts: [AccrueKind: Int]

  func count(_ item: Item) -> Int {
    counts[item.kind] ?? 0
  }

  static func read(_ store: VaultStore) async throws(StoreError) -> VaultContents {
    try await store.read { transaction in
      var counts = [AccrueKind: Int]()
      for kind in Set(Item.allCases.map(\.kind)) {
        counts[kind] = try transaction.states(ofKind: kind.entityKind, scope: .vault).count { isLive($0.state) }
      }
      return VaultContents(counts: counts)
    }
  }

  private static func isLive(_ state: EntityState) -> Bool {
    switch state {
    case .purged: false
    case .appended: true
    case .record(let record): record[field: "removed"]?.value.boolValue != true
    case .revisioned(let document): document[field: "removed"]?.value.boolValue != true
    }
  }
}
