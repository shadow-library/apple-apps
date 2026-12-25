import AccrueCore
import Foundation
import ShadowAI
import ShadowAppShell
import ShadowCore
import ShadowJobs
import ShadowStore
import ShadowSyncRuntime
import SwiftUI
import Testing

@testable import Accrue

@MainActor
@Suite("Shadow Accrue demo", TestTimeLimit.standard)
struct AccrueDemoTests {
  private let root = FileManager.default.temporaryDirectory.appending(path: "AccrueDemoTests-\(UUID().uuidString)", directoryHint: .isDirectory)

  private var demoDirectory: URL { root.appending(path: DemoDirectory.name, directoryHint: .isDirectory) }
  private var ownerDirectory: URL { root.appending(path: "Vaults", directoryHint: .isDirectory) }

  private func session() -> AccrueDemoSession {
    let directory = demoDirectory
    return AccrueDemoEnvironment.session(directory: { directory }, pace: .zero)
  }

  private func entered() async throws -> (session: AccrueDemoSession, demo: AccrueDemoEnvironment, opened: AccrueOpenedVault) {
    let session = session()
    await session.enter()
    let demo = try #require(session.active)
    return (session, demo, try #require(demo.vault.opened))
  }

  private func owner() async throws -> AccrueOpenedVault {
    try await AccrueVaultOpener.open(.vault(try AccrueVault(directory: ownerDirectory)))
  }

  private func snapshot(_ directory: URL) throws -> [String: Data] {
    let base = directory.standardizedFileURL.path(percentEncoded: false)
    var files: [String: Data] = [:]
    for case let url as URL in FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey]) ?? FileManager.DirectoryEnumerator() {
      guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
      files[String(url.standardizedFileURL.path(percentEncoded: false).dropFirst(base.count))] = try Data(contentsOf: url)
    }
    return files
  }

  private func grant(_ requirement: AIConsentRequirement, in store: VaultStore) async throws {
    try await store.write { transaction in
      try AIConsent.decide(
        .granted, provider: DemoModelProvider.host, dataClass: requirement.dataClass, summary: requirement.disclosure, atMillis: 1, in: &transaction)
    }
  }

  private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }

  @Test("should leave the owner's vault byte for byte as it was after entering the demo, writing in it and leaving")
  func shouldNeverTouchTheOwnersVault() async throws {
    defer { try? FileManager.default.removeItem(at: root) }
    let owner = try await owner()
    try await AccrueScreenContext(owner).writer.write { moment, transaction in
      _ = try BudgetEdits.create(BudgetDraft(currency: MoneyFixture.euro, period: .monthly), id: MoneyFixture.main, today: moment.today, in: &transaction)
    }
    try await MoneyFixture.expense(AccrueScreenContext(owner), 1_840, merchant: "The owner's lighthouse")
    let before = try snapshot(ownerDirectory)

    let (session, _, opened) = try await entered()
    let demo = AccrueScreenContext(opened)
    let currency = try #require(try await MoneyFixture.options(demo).budgets.currencies.first)
    try await MoneyFixture.expense(demo, 500, currency, merchant: "The demo's harbour")
    try await grant(InsightConsent.call, in: opened.store)
    try await grant(ReceiptStructuring.consent, in: opened.store)
    await session.leave()

    #expect(try snapshot(ownerDirectory) == before)
    #expect(!before.isEmpty)
    #expect(try await MoneyFixture.liveExpenses(AccrueScreenContext(owner)).map(\.merchant) == ["The owner's lighthouse"])
    #expect(try await owner.store.read { transaction in try Ledger.entries(in: transaction) }.isEmpty)
    #expect(!exists(demoDirectory))
  }

  @Test("should open the demo in its own directory with the sample months, subscriptions and no sync")
  func shouldOpenASeededDemo() async throws {
    defer { try? FileManager.default.removeItem(at: root) }
    let (session, demo, opened) = try await entered()

    #expect(exists(demoDirectory.appending(path: "Default/vault.sqlite")))
    #expect(try await AccrueDemo.isSeeded(opened.store))
    let book = try await opened.store.read { transaction in try MoneyBook.load(from: transaction) }
    #expect(book.subscriptions.map(\.name).sorted() == ["Climbing gym", "Cloud storage", "Music streaming"])
    #expect(!book.expenses.isEmpty)
    #expect(demo.ai.isDemo && demo.ai.hasUsableProvider)
    #expect(demo.sync.status == .off && demo.sync.runtime == nil)
    #expect(ConsentDisclosure.accrueDemo.map(\.requirement) == ConsentDisclosure.accrue.map(\.requirement))
    #expect(AccrueScreenContext(opened).isDemo)
    await session.leave()
    #expect(!exists(demoDirectory))
  }

  @Test("should answer an insight in the demo, with its consent and its call ledgered in the demo's own store")
  func shouldAnswerAnInsightInTheDemo() async throws {
    defer { try? FileManager.default.removeItem(at: root) }
    let owner = try await owner()
    let (session, demo, opened) = try await entered()
    try await grant(InsightConsent.call, in: opened.store)
    let access = try #require(demo.insights.access(for: AccrueScreenContext(opened)))

    #expect(await access.isProviderReady())
    guard case .started(let handle) = try await access.engine.ask("Where did the money go this month?", id: UUID()) else {
      Issue.record("the question did not start")
      return
    }

    #expect(await handle.result == .settled(.succeeded))
    let result = try #require(try await InsightResults.listing(in: opened.store).first)
    #expect(!result.answer.isEmpty)
    let ledger = try await opened.store.read { transaction in try Ledger.entries(in: transaction) }
    #expect(!ledger.isEmpty && ledger.allSatisfy(\.isDemo))
    #expect(try await owner.store.read { transaction in try Ledger.entries(in: transaction) }.isEmpty)
    await session.leave()
  }

  @Test("should script insight replies the insight schema accepts, in the demo and in a UI test")
  func shouldScriptValidInsights() {
    for script in [DemoScript.accrue, .accrueUITest] {
      let replies = script.rules.filter { $0.match.schema == InsightPrompt.schemaName }.flatMap(\.replies)
      #expect(!replies.isEmpty)
      for reply in replies {
        guard case .json(let value) = reply else {
          Issue.record("an insight reply is not JSON")
          continue
        }
        #expect(StructuredSchema.validate(CanonicalJSON.encode(value), against: InsightPrompt.schema).isEmpty)
      }
    }
  }

  @Test("should script a receipt reply the receipt schema accepts, read as the expense form reads it")
  func shouldReadAReceiptInTheDemo() async throws {
    defer { try? FileManager.default.removeItem(at: root) }
    let reply = try #require(DemoRule.accrueReceipt.replies.first)
    guard case .json(let value) = reply else {
      Issue.record("the receipt reply is not JSON")
      return
    }
    #expect(StructuredSchema.validate(CanonicalJSON.encode(value), against: ReceiptStructuring.schema).isEmpty)

    let (session, demo, opened) = try await entered()
    try await grant(ReceiptStructuring.consent, in: opened.store)
    let reading = try await ReceiptStructuring.read("HARBOUR ST BAKERY\nTOTAL 14.80", router: demo.ai.router(store: opened.store))

    #expect(reading.total == .read("14.80"))
    #expect(reading.merchant == "Harbour Street Bakery")
    #expect(reading.category == CategoryKey("food"))
    #expect(!reading.needsReview)
    await session.leave()
  }

  @Test("should enter the demo when launched with its argument, and only then")
  func shouldEnterWithTheLaunchArgument() async throws {
    defer { try? FileManager.default.removeItem(at: root) }
    let plain = session()
    await plain.launched(arguments: ["Shadow Accrue"])
    #expect(plain.isOff)

    let launched = session()
    await launched.launched(arguments: ["Shadow Accrue", DemoDirectory.launchArgument])

    let demo = try #require(launched.active)
    #expect(try await AccrueDemo.isSeeded(try #require(demo.vault.opened).store))
    await launched.leave()
    #expect(launched.isOff)
    #expect(!exists(demoDirectory))
  }
}

@MainActor
@Suite("Shadow Accrue window runtimes", TestTimeLimit.standard)
struct AccrueWindowRuntimesTests {
  private final class Followed {
    var synced: [ObjectIdentifier] = []
  }

  private let scratch = ScratchDefaults()
  private let root = FileManager.default.temporaryDirectory.appending(path: "AccrueWindowTests-\(UUID().uuidString)", directoryHint: .isDirectory)

  private func windows(_ followed: Followed) throws -> AccrueWindowRuntimes {
    let vault = AccrueVaultModel(
      open: { _ throws(VaultOpenError) in
        do throws(AccrueVaultOpenError) {
          return try await AccrueVaultOpener.open(.inMemory)
        } catch {
          throw error.vaultOpenError
        }
      }, hasUnlockedSinceBoot: { true })
    let ai = AIServices.accrue(defaults: scratch.defaults)
    let sync = SyncRuntimes(identity: .accrue) { synced, _ in
      followed.synced.append(ObjectIdentifier(synced.store))
      return nil
    }
    let owner = AccrueRuntimeSet(vault: vault, ai: ai, sync: sync, insights: AccrueInsights(ai: ai, trustedClock: vault.trustedClock), closer: BudgetPeriodCloser())
    let directory = root.appending(path: DemoDirectory.name, directoryHint: .isDirectory)
    return AccrueWindowRuntimes(
      owner: owner, demo: AccrueDemoEnvironment.session(directory: { directory }, pace: .zero),
      ownerVaultChanged: {
        owner.closer?.follow(vault.opened)
        guard let opened = vault.opened else { return }
        await sync.launch(AccrueSyncWorld.vault(opened.store), trustedClock: vault.trustedClock)
        await owner.insights.follow(opened)
      })
  }

  @Test("should keep the owner's sync, insights and closes on the owner's vault while the demo runs, hand them every scene phase, and give the window back")
  func shouldKeepTheOwnersRuntimesOnTheirVault() async throws {
    defer { try? FileManager.default.removeItem(at: root) }
    let followed = Followed()
    let windows = try windows(followed)
    let owner = windows.owner
    await owner.vault.open()
    await windows.activeVaultChanged()
    let ownerVault = try #require(owner.vault.opened)

    await windows.demo.enter()
    let demo = try #require(windows.demo.active)
    #expect(windows.isDemo && windows.active.vault === demo.vault)
    #expect(windows.active.closer == nil, "the demo closes no period")
    await windows.activeVaultChanged()
    let demoVault = try #require(demo.vault.opened)

    #expect(followed.synced == [ObjectIdentifier(ownerVault.store)])
    #expect(owner.insights.access(for: AccrueScreenContext(ownerVault)) != nil)
    #expect(owner.insights.access(for: AccrueScreenContext(demoVault)) == nil)
    #expect(demo.insights.access(for: AccrueScreenContext(demoVault)) != nil)

    await windows.phaseChanged(.background)
    #expect(!owner.insights.isActive)
    #expect(!demo.insights.isActive)
    await windows.phaseChanged(.active)
    #expect(owner.insights.isActive)
    #expect(demo.insights.isActive)

    #expect(owner.closer?.isFollowingDays == true)

    await windows.demo.leave()
    #expect(!windows.isDemo && windows.active.vault === owner.vault)
    #expect(windows.active.insights === owner.insights)
    #expect(followed.synced == [ObjectIdentifier(ownerVault.store)])
  }

  @Test("should enter the demo from the welcome without writing the owner's settings, and return to onboarding on leaving")
  func shouldEnterTheDemoFromOnboarding() async throws {
    defer { try? FileManager.default.removeItem(at: root) }
    let windows = try windows(Followed())
    let owner = windows.owner
    await owner.vault.open()
    await windows.activeVaultChanged()
    let ownerVault = try #require(owner.vault.opened)
    let gate = OnboardingGate()
    let watching = Task { await gate.run(store: ownerVault.store) }
    defer { watching.cancel() }
    try await until("onboarding") { gate.state == .needed }

    await windows.demo.enter()
    #expect(windows.active.vault !== owner.vault)
    await windows.activeVaultChanged()
    await windows.demo.leave()

    #expect(windows.active.vault === owner.vault)
    #expect(gate.state == .needed)
    #expect(try await ownerVault.store.read { transaction in try OnboardingStanding.isNeeded(in: transaction) })
    #expect(try await MoneyFixture.expenseEntries(AccrueScreenContext(ownerVault)).isEmpty)
    let returning = OnboardingGate()
    let rewatching = Task { await returning.run(store: ownerVault.store) }
    defer { rewatching.cancel() }
    try await until("onboarding again") { returning.state == .needed }
    #expect(OnboardingModel(context: AccrueScreenContext(ownerVault)).isWelcoming)
  }

  @Test("should keep the demo's device choices in the demo's own defaults, never the owner's, and empty them on leaving")
  func shouldKeepTheDemosChoicesOutOfTheOwnersDefaults() async throws {
    defer { try? FileManager.default.removeItem(at: root) }
    let before = UserDefaults.standard.object(forKey: AccrueWelcomeRecord.key) as? NSObject
    let directory = root.appending(path: DemoDirectory.name, directoryHint: .isDirectory)
    let session = AccrueDemoEnvironment.session(directory: { directory }, pace: .zero)
    await session.enter()
    let context = AccrueScreenContext(try #require(session.active?.vault.opened))
    let suite = DemoDefaults.suite(for: .accrue)

    AccrueWelcomeRecord(defaults: context.defaults).markSeen()

    #expect(AccrueWelcomeRecord(defaults: suite).isSeen)
    #expect(UserDefaults.standard.object(forKey: AccrueWelcomeRecord.key) as? NSObject == before)
    await session.leave()
    #expect(!AccrueWelcomeRecord(defaults: suite).isSeen)
  }

  @Test("should show the samples in a currency their prices fit", arguments: [("en_GB", "GBP"), ("en_US", "USD"), ("en_IN", "EUR"), ("ja_JP", "EUR")])
  func shouldFitTheDemoCurrency(locale: String, currency: String) {
    #expect(AccrueDemoEnvironment.currency(for: Locale(identifier: locale)).code == currency)
  }
}
