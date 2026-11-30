import Observation
import ShadowAI
import ShadowAppShell
import ShadowStore
import SwiftUI

/// What only `ProviderGate` hands an action it lets start, so a start that skipped the gate does not compile.
struct ProviderClearance: Sendable {
  fileprivate init() {}
}

/// Holds an action that would start AI work on this device while the provider sheet asks for a provider, and runs it once, after one is connected. An
/// action refused for consent is held again while the consent sheet asks, and runs once more after the sending is allowed.
@MainActor
@Observable
final class ProviderGate {
  var needsProvider = false
  var consent: AIConsentRequest?
  @ObservationIgnored private var awaiting: (@MainActor (ProviderClearance) async -> AIConsentRequest?)?
  /// Counts what was asked of the gate, so an action that ends after a newer one was asked is not held again over it.
  @ObservationIgnored private var asked = 0

  func perform(providerReady: Bool, _ action: @escaping @MainActor () async -> Void) async {
    await start(providerReady: providerReady) { _ in
      await action()
      return nil
    }
  }

  /// `action` answers the consent its start was refused for, or nil once it started or was refused for a reason it shows itself.
  func start(providerReady: Bool, _ action: @escaping @MainActor (ProviderClearance) async -> AIConsentRequest?) async {
    asked += 1
    awaiting = action
    guard providerReady else {
      needsProvider = true
      return
    }
    await resume()
  }

  /// A job line's start, which always runs here, so it asks for a provider whatever device the job is placed on.
  func start(_ start: JobLineStart, on runtime: JobRuntime, services: AIServices, refused: @escaping @MainActor (PresentedError) -> Void) async {
    await self.start(providerReady: services.isReadyForStandardCalls) { clearance in
      switch await runtime.start(start, cleared: clearance) {
      case .started: return nil
      case .waitingForConsent(let request): return request
      case .refused(let error):
        refused(error)
        return nil
      }
    }
  }

  func providerConnected() async {
    await resume()
  }

  func consentAllowed() async {
    await resume()
  }

  /// Review Permission: the consent the runtime waits for, with no action held behind it.
  func ask(_ request: AIConsentRequest?) {
    asked += 1
    awaiting = nil
    consent = request
  }

  private func resume() async {
    guard let action = awaiting else { return }
    awaiting = nil
    let held = asked
    guard let request = await action(ProviderClearance()), asked == held else { return }
    awaiting = action
    consent = request
  }
}

extension View {
  /// The provider and consent sheets of `gate`; `onAllowed` runs once sending is allowed, before the held action runs again.
  func providerGate(_ gate: ProviderGate, services: AIServices, store: VaultStore, onAllowed: @escaping () -> Void = {}) -> some View {
    modifier(ProviderGateSheets(gate: gate, services: services, store: store, onAllowed: onAllowed))
  }
}

private struct ProviderGateSheets: ViewModifier {
  @Bindable var gate: ProviderGate
  let services: AIServices
  let store: VaultStore
  let onAllowed: () -> Void

  func body(content: Content) -> some View {
    content
      .aiProviderSheet(isPresented: $gate.needsProvider, services: services) { Task { await gate.providerConnected() } }
      .aiConsentSheet($gate.consent, services: services, store: store) {
        onAllowed()
        Task { await gate.consentAllowed() }
      }
  }
}
