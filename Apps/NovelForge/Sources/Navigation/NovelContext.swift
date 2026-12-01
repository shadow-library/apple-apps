import Foundation
import NovelForgeCore
import ShadowJobs
import ShadowStore

struct NovelContext: Sendable {
  let store: VaultStore
  let novel: UUID
  /// This device's, which the card writes read when they decide on unrestricted writing.
  let ageGate: AgeGate
  /// The vault's lease clock, as its job runtime builds it, which the card actions judge other devices' leases by.
  let leases: LeaseClock

  init(store: VaultStore, novel: UUID, ageGate: AgeGate = AgeGate(passed: false), leases: LeaseClock = LeaseClock(trusted: nil)) {
    self.store = store
    self.novel = novel
    self.ageGate = ageGate
    self.leases = leases
  }
}
