import AccrueCore
import Foundation
import OSLog
import ShadowAI
import ShadowAppShell
import ShadowCore
import ShadowStore

typealias AccrueDemoSession = DemoSession<AccrueDemoEnvironment>

/// What the demo runs on in place of the owner's: its own vault in the demo's directory with the sample months, `AIServices.demo`, a sync that
/// never attaches, and its own insights. No reminder is scheduled for it.
final class AccrueDemoEnvironment {
  let vault: AccrueVaultModel
  let ai: AIServices
  let sync: SyncRuntimes
  let insights: AccrueInsights

  init(directory: URL, deviceZone: @escaping @Sendable () -> TimeZone = { TimeZone.current }, locale: Locale = .current, pace: Duration = DemoModelProvider.readingPace) {
    let currency = Self.currency(for: locale)
    vault = AccrueVaultModel { wallClock throws(VaultOpenError) in
      do throws(AccrueVaultOpenError) {
        return try await Self.open(directory, clock: .launch(wallClock: wallClock, deviceZone: deviceZone), currency: currency)
      } catch {
        throw error.vaultOpenError
      }
    }
    ai = .accrueDemo(pace: pace)
    sync = SyncRuntimes(identity: .accrue, factory: nil)
    insights = AccrueInsights(ai: ai, trustedClock: vault.trustedClock)
  }

  /// The sample amounts are the size of prices in euros, so a currency whose prices are far larger or smaller gives way to it.
  nonisolated static func currency(for locale: Locale) -> CurrencyCode {
    let standard = SettingsCurrencies.standard(for: locale)
    guard !["EUR", "GBP", "USD", "CAD", "AUD", "NZD", "CHF", "SGD"].contains(standard.code) else { return standard }
    return CurrencyCode("EUR") ?? standard
  }

  var runtimes: AccrueRuntimeSet { AccrueRuntimeSet(vault: vault, ai: ai, sync: sync, insights: insights) }

  static func session(directory: @escaping AccrueDemoSession.Locate = DemoDirectory.appLocation, pace: Duration = DemoModelProvider.readingPace) -> AccrueDemoSession {
    AccrueDemoSession(
      directory: directory, defaultsSuite: DemoDefaults.suiteName(for: .accrue),
      start: { directory in
        let demo = AccrueDemoEnvironment(directory: directory, pace: pace)
        await demo.vault.open()
        await demo.vaultChanged()
        return demo
      },
      stop: { demo in await demo.close() })
  }

  /// The demo is entered from the screen, so its insights start in the foreground.
  func vaultChanged() async {
    await insights.phaseChanged(isActive: true)
    await insights.follow(vault.opened)
  }

  func close() async {
    await insights.follow(nil)
    guard let store = vault.opened?.store else { return }
    do {
      try store.close()
    } catch {
      Self.logger.notice("The demo store was still in use as it closed code=\(error.code, privacy: .public)")
    }
  }

  @concurrent
  nonisolated private static func open(_ directory: URL, clock: AccrueClock, currency: CurrencyCode) async throws(AccrueVaultOpenError) -> AccrueOpenedVault {
    let vault: AccrueVault
    do {
      vault = try AccrueVault(directory: directory)
    } catch {
      throw .locationUnavailable(error.localizedDescription)
    }
    var opened = try await AccrueVaultOpener.open(.vault(vault), clock: clock)
    opened.isDemo = true
    do {
      guard try await !AccrueDemo.isSeeded(opened.store) else { return opened }
      try await AccrueDemo.seed(opened.store, now: clock.now(), zone: clock.deviceZone(), currency: currency)
    } catch {
      throw .openFailed(error.localizedDescription)
    }
    return opened
  }

  nonisolated private static var logger: Logger { Logger(subsystem: AppIdentity.accrue.id, category: "demo") }
}

extension ConsentDisclosure {
  /// The owner's disclosures under the same ids, saying what the demo does with each: nothing leaves the device.
  nonisolated static let accrueDemo = accrue.map { disclosure in
    ConsentDisclosure(
      id: disclosure.id, dataClass: disclosure.dataClass, title: { disclosure.title },
      explanation: { _ in
        String(localized: "In the demo, answers come from a script on this device and use only the sample data. Nothing is sent anywhere.", table: "Demo")
      })
  }
}

extension DemoRule {
  /// A receipt read in the demo always gives the same bakery total; its currency, category and date are left to the form.
  nonisolated static let accrueReceipt = DemoRule(
    DemoMatch(schema: ReceiptStructuring.schemaName),
    replies: [.json(["amount": "14.80", "currency": .null, "merchant": "Harbour Street Bakery", "category": "food", "date": .null, "confidence": 1])])
}

extension DemoScript {
  nonisolated static let accrue = DemoScript(rules: AccrueDemo.insightRules() + [.accrueReceipt], fallback: AccrueDemo.fallback)
}

extension AIServices {
  static func accrueDemo(pace: Duration = DemoModelProvider.readingPace) -> AIServices {
    demo(identity: .accrue, script: .accrue, disclosures: ConsentDisclosure.accrueDemo, requestGuard: { _ in nil }, pace: pace)
  }
}
