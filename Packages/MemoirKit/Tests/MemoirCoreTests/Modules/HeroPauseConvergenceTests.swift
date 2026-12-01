import Foundation
import ShadowCore
import ShadowStore
import ShadowTestSupport
import Testing

@testable import MemoirCore

@Suite("Hero pause convergence", TestTimeLimit.standard)
struct HeroPauseConvergenceTests {
  private static let fifth = BudgetFixture.date("2026-10-05")
  private static let sixth = BudgetFixture.date("2026-10-06")
  private static let seventh = BudgetFixture.date("2026-10-07")
  private static let ninth = BudgetFixture.date("2026-10-09")
  private static let twentieth = BudgetFixture.date("2026-10-20")

  private static func pauses(in store: VaultStore) async throws -> [HeroPauseRecord] {
    try await store.read { transaction in try HeroPauseRecord.listing(in: transaction) }.entries.map(\.record).sorted { $0.from < $1.from }
  }

  @Test func shouldKeepEveryDevicesPauseAndEndOneLeftOpenAfterHeroCameBack() async throws {
    let replicas = try await CausalReplicas(CausalReplicaSetup(count: 2, registry: MemoirSchema.mainRegistry, seed: 7))
    _ = try await replicas.write(0) { transaction in try HeroPauses.begin(on: Self.fifth, in: &transaction) }
    _ = try await replicas.write(1) { transaction in try HeroPauses.begin(on: Self.fifth, in: &transaction) }
    try await replicas.settle()
    #expect(try await Self.pauses(in: replicas.store(1)) == [HeroPauseRecord(from: Self.fifth, through: nil)], "one pause for one day")

    _ = try await replicas.write(0) { transaction in try HeroPauses.end(on: Self.ninth, in: &transaction) }
    _ = try await replicas.write(1) { transaction in
      try HeroPauses.end(on: Self.sixth, in: &transaction)
      try HeroPauses.begin(on: Self.seventh, in: &transaction)
    }
    try await replicas.settle()
    let merged = try await Self.pauses(in: replicas.store(0))
    #expect(try await Self.pauses(in: replicas.store(1)) == merged)
    #expect(merged.map(\.from) == [Self.fifth, Self.seventh], "each device's pause survives")
    #expect(merged.last?.through == nil, "device 1 turned Hero off again after device 0 turned it on")

    _ = try await replicas.write(0) { transaction in try HeroPauses.end(on: Self.twentieth, in: &transaction) }
    try await replicas.settle()
    let ended = try await Self.pauses(in: replicas.store(1))
    #expect(ended.allSatisfy { $0.through != nil })
    #expect(ended.last == HeroPauseRecord(from: Self.seventh, through: Self.twentieth))
  }
}
