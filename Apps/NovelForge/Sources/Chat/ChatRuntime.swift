import Foundation
import NovelForgeCore
import OSLog
import Observation
import ShadowAppShell
import ShadowCore
import ShadowJobs
import ShadowStore

/// One turn engine per open vault, shared by every window: the engine alone knows which turns run here, so a second engine on the same vault would read a
/// running turn as interrupted and resume it twice.
@MainActor
@Observable
final class ChatRuntimes {
  @ObservationIgnored private var current: (store: ObjectIdentifier, runtime: ChatRuntime)?
  @ObservationIgnored private let adult: AdultConfirmationModel
  @ObservationIgnored private let trustedClock: TrustedClock

  /// `trustedClock` is the vault's, which the engine's card actions read leases at, as the job runtime does.
  init(adult: AdultConfirmationModel, trustedClock: TrustedClock) {
    self.adult = adult
    self.trustedClock = trustedClock
    adult.changed = { [weak self] confirmed in self?.current?.runtime.ageConfirmationChanged(confirmed: confirmed) }
  }

  func runtime(for store: VaultStore, services: AIServices) -> ChatRuntime {
    if let current, current.store == ObjectIdentifier(store) { return current.runtime }
    current?.runtime.shutDown()
    let created = ChatRuntime.live(store: store, services: services, adult: adult, trustedClock: trustedClock)
    current = (ObjectIdentifier(store), created)
    return created
  }

  func launch(_ store: VaultStore?, services: AIServices) async {
    guard let store else { return }
    await runtime(for: store, services: services).launch()
  }

  /// The store the current runtime serves.
  var store: VaultStore? { current?.runtime.store }

  func stopWork(on novel: UUID) async {
    await current?.runtime.stopWork(on: novel)
  }

  /// Interrupts the turns running on the current vault and returns once they ended, before its library closes.
  func stopRunning() async {
    await current?.runtime.engine.stopRunning()
  }
}

@MainActor
final class ChatRuntime {
  nonisolated private static let logger = Logger(subsystem: "com.shadow.apps.novelforge", category: "chat")

  let store: VaultStore
  let engine: ChatTurnEngine
  private var novels: [UUID: ChatNovelModel] = [:]
  private let settler: CostSettler?
  private let access: UnrestrictedAccess
  private let providerReady: () -> Bool
  private var launching: Task<Void, Never>?

  init(
    store: VaultStore, engine: ChatTurnEngine, settler: CostSettler? = nil, access: UnrestrictedAccess = .none, providerReady: @escaping () -> Bool = { true }
  ) {
    self.store = store
    self.engine = engine
    self.settler = settler
    self.access = access
    self.providerReady = providerReady
  }

  /// `trustedClock` is the vault's: the card actions the launch sweep runs read leases at it, as the job runtime does.
  static func live(store: VaultStore, services: AIServices, adult: AdultConfirmationModel, trustedClock: TrustedClock) -> ChatRuntime {
    let engine = ChatTurnEngine(
      store: store, router: { await services.router(store: store) }, consent: ConsentDisclosure.novelText.requirement, ageGate: adult.gate,
      leases: LeaseClock(trusted: trustedClock), embedders: services.embedders)
    return ChatRuntime(
      store: store, engine: engine, settler: services.settler(for: store), access: .live(services: services, adult: adult),
      providerReady: { services.isReadyForStandardCalls })
  }

  func model(for context: NovelContext) -> ChatNovelModel {
    let model = novels[context.novel] ?? ChatNovelModel(context: context, engine: engine, access: access)
    model.turnEnded = { [settler] in settler?.settle() }
    model.providerReady = providerReady
    novels[context.novel] = model
    return model
  }

  func shutDown() {
    settler?.shutDown()
  }

  /// Before the novel is deleted; a turn that cannot be stopped finds its chat gone and writes nothing.
  func stopWork(on novel: UUID) async {
    do throws(StoreError) {
      try await engine.cancel(novel: novel)
    } catch {
      Self.logger.error("A novel's chat turns could not be stopped code=\(error.code, privacy: .public)")
    }
    novels[novel] = nil
  }

  func ageConfirmationChanged(confirmed: Bool) {
    for model in novels.values { model.ageConfirmationChanged(confirmed: confirmed) }
  }

  /// Once per vault open: pending card actions run, interrupted turns resume or end, and every open chat and Waiting on you then read their turns again.
  func launch() async {
    if let launching { return await launching.value }
    settler?.settleLeftovers()
    let engine = engine
    let task = Task { [weak self] in
      do throws(StoreError) {
        let resumed = try await engine.resumeInterruptedTurns()
        Self.logger.info("Resumed interrupted chat turns count=\(resumed.count, privacy: .public)")
      } catch {
        Self.logger.error("Interrupted chat turns could not be resumed code=\(error.code, privacy: .public)")
      }
      for novel in self?.novels.values.map({ $0 }) ?? [] { await novel.refreshActivities() }
    }
    launching = task
    await task.value
  }
}
