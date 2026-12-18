import AccrueCore
import Foundation
import ShadowAppShell
import ShadowStore

nonisolated struct AccrueScreenContext: Sendable {
  let writer: AccrueWriter
  let isDemo: Bool

  init(store: VaultStore, clock: AccrueClock, isDemo: Bool = false) {
    writer = AccrueWriter(store: store, clock: clock)
    self.isDemo = isDemo
  }

  init(_ opened: AccrueOpenedVault) {
    self.init(store: opened.store, clock: opened.clock, isDemo: opened.isDemo)
  }

  static func inMemory(clock: AccrueClock = .device) throws -> AccrueScreenContext {
    AccrueScreenContext(store: try AccrueStore.openInMemory(wallClock: clock.now), clock: clock)
  }

  var store: VaultStore { writer.store }

  var clock: AccrueClock { writer.clock }

  /// Where this device's own choices about the vault's screens are kept: the demo keeps its in the demo's suite, never in the owner's defaults.
  var defaults: UserDefaults { isDemo ? DemoDefaults.suite(for: .accrue) : AccrueDeviceDefaults.suite }

  func today() async throws(AccrueWriteError) -> AccrueToday {
    let zone: AccountZone
    do {
      zone = try await AccountZone.load(from: store)
    } catch {
      throw AccrueWriteError(error)
    }
    do throws(CalendarError) {
      return try clock.today(in: zone)
    } catch {
      throw .clock(error)
    }
  }

  func observeToday() -> AsyncThrowingStream<AccrueToday, any Error> {
    AccountDays.observe(in: store, clock: clock)
  }
}
