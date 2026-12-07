import Foundation
import ShadowCore
import ShadowStore

enum DraftIdentity {
  static func of(_ state: EntityState?) -> String? {
    guard case .revisioned(let revisioned)? = state, let life = revisioned[field: CommonField.removed.rawValue] else { return nil }
    return life.clock.description
  }

  static func current<Transaction: StateReading & ~Copyable>(novel: UUID, chapter: Int, in transaction: borrowing Transaction) throws(StoreError) -> String? {
    guard let ref = try? DraftRecord.ref(novel: novel, chapter: chapter) else { return nil }
    return of(try transaction.state(of: ref, scope: .vault))
  }
}
