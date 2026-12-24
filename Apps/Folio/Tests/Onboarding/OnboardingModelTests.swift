import FolioCore
import Foundation
import ShadowAppShell
import ShadowCore
import ShadowSyncRuntime
import ShadowTestSupport
import Testing

@testable import Folio

@MainActor
@Suite("OnboardingModel", TestTimeLimit.standard)
struct OnboardingModelTests {
  /// A storage that says what the test wants.
  private final class Storage {
    var reading = OnboardingSync.Reading.settled
    var lacksPhrase = false
    private(set) var looks = 0

    var sync: OnboardingSync {
      OnboardingSync {
        self.looks += 1
        return self.reading
      } glance: {
        self.reading
      } lacksPhrase: {
        self.lacksPhrase
      }
    }
  }

  private let storage = Storage()

  private func model(_ workspace: FolioWorkspace) -> OnboardingModel { OnboardingModel(workspace: workspace, sync: storage.sync) }

  private func workspace() throws -> FolioWorkspace { FolioWorkspace(try FolioStore.openInMemory()) }

  private func pages(_ workspace: FolioWorkspace) async throws -> Int { try await workspace.read { try $0.pages(in: .workspace).count } }

  private func atTheBeginning(_ model: OnboardingModel, _ choice: SyncStorageChoice = .thisDevice) async {
    model.start()
    await model.stored(choice)
    if choice != .thisDevice { await model.look() }
    #expect(model.stage == .beginning)
  }

  @Test("should offer the ways to begin in an empty workspace on this device, and add the starter pages once")
  func shouldAddStarterPagesOnce() async throws {
    let workspace = try workspace()
    let model = model(workspace)
    #expect(model.stage == .welcome)
    await atTheBeginning(model)
    #expect(try await BackupRestorer(workspace).isEmpty(), "nothing is written before a choice")
    async let first: Void = model.addStarterPages()
    async let second: Void = model.addStarterPages()
    _ = await (first, second)
    let outcome = try #require(model.outcome)
    #expect(outcome.answer == .local)
    let landing = try #require(outcome.landing)
    #expect(try await workspace.read { try $0.page(landing) } != nil)
    let count = try await pages(workspace)
    #expect(count > 0)

    // Stopped before the answer was kept, the app asks again and finds what is there.
    let again = self.model(workspace)
    again.start()
    await again.stored(.thisDevice)
    #expect(again.outcome == OnboardingModel.Outcome(answer: .local, landing: nil))
    #expect(try await pages(workspace) == count)
  }

  @Test("should begin empty without writing anything")
  func shouldBeginEmpty() async throws {
    let workspace = try workspace()
    let model = model(workspace)
    await atTheBeginning(model)
    await model.beginEmpty()
    #expect(model.outcome == OnboardingModel.Outcome(answer: .local, landing: nil))
    #expect(try await BackupRestorer(workspace).isEmpty())
  }

  @Test(
    "should wait for a connected storage before it offers anything",
    arguments: [(OnboardingSync.Reading.looking, OnboardingModel.Arrival.looking), (.needsKey, .needsKey), (.stuck, .stuck)])
  func shouldWaitForTheStorage(reading: OnboardingSync.Reading, arrival: OnboardingModel.Arrival) async throws {
    let workspace = try workspace()
    let model = model(workspace)
    storage.reading = reading
    model.start()
    await model.stored(.connected(.iCloud))
    await model.look()
    #expect(model.stage == .arriving && model.arrival == arrival && model.outcome == nil)
    await model.addStarterPages()
    #expect(try await pages(workspace) == 0)

    model.openNow()
    #expect(model.outcome == OnboardingModel.Outcome(answer: .synced, landing: nil))
    #expect(try await BackupRestorer(workspace).isEmpty(), "going on adds nothing beside what may arrive")
  }

  @Test("should not read the storage again at every news of sync, but once more before it stops waiting")
  func shouldNotKeepTheStorageBusy() async throws {
    let model = model(try workspace())
    storage.reading = .looking
    model.start()
    await model.stored(.connected(.iCloud))
    await model.look()
    storage.reading = .stuck
    for _ in 0..<5 { await model.glance() }
    #expect(storage.looks == 1 && model.arrival == .stuck)
    storage.reading = .settled
    await model.glance()
    #expect(storage.looks == 2 && model.stage == .beginning)
  }

  @Test("should skip the ways to begin when a workspace has arrived")
  func shouldSkipTheChoiceForAnArrivedWorkspace() async throws {
    let workspace = try workspace()
    let model = model(workspace)
    storage.reading = .looking
    model.start()
    await model.stored(.connected(.iCloud))
    await model.look()
    try await PageWrites(workspace).createPage(PageDraft(title: "Diary"), in: .workspace)
    storage.reading = .settled
    await model.look()
    #expect(model.outcome == OnboardingModel.Outcome(answer: .synced, landing: nil))
    #expect(try await WorkspaceWorld.pages(workspace) == ["Diary"])
  }

  @Test("should not offer the ways to begin beside a workspace whose pages were all deleted")
  func shouldRespectAnEmptiedWorkspace() async throws {
    let workspace = try workspace()
    let page = try await PageWrites(workspace).createPage(PageDraft(title: "Diary"), in: .workspace).page
    try await PageWrites(workspace).trash([page])
    try await PageWrites(workspace).emptyTrash()
    let model = model(workspace)
    model.start()
    await model.stored(.connected(.iCloud))
    await model.look()
    #expect(model.outcome?.answer == .synced)
  }

  @Test("should ask for the storage again when it was disconnected meanwhile")
  func shouldGoBackWhenTheStorageIsGone() async throws {
    let model = model(try workspace())
    storage.reading = .off
    model.start()
    await model.stored(.connected(.iCloud))
    await model.look()
    #expect(model.stage == .storage && model.outcome == nil)
  }

  @Test("should wait after all when a storage was connected elsewhere while the owner chose")
  func shouldNoticeAStorageConnectedMeanwhile() async throws {
    let workspace = try workspace()
    let model = model(workspace)
    await atTheBeginning(model)
    storage.reading = .looking
    await model.addStarterPages()
    #expect(model.stage == .arriving && model.outcome == nil)
    #expect(try await pages(workspace) == 0)
    storage.reading = .settled
    await model.look()
    #expect(model.stage == .beginning)
    await model.beginEmpty()
    #expect(model.outcome?.answer == .synced)
  }

  @Test("should offer a recovery phrase only for a synced workspace that has none, and go on without one")
  func shouldOfferAPhrase() async throws {
    storage.lacksPhrase = true
    let local = model(try workspace())
    await atTheBeginning(local)
    await local.beginEmpty()
    #expect(local.outcome?.answer == .local)

    let synced = model(try workspace())
    await atTheBeginning(synced, .connected(.iCloud))
    await synced.addStarterPages()
    #expect(synced.stage == .phrase && synced.outcome == nil)
    await synced.phraseClosed()
    #expect(synced.outcome == nil, "the sheet was closed without making one")
    synced.skipPhrase()
    #expect(synced.outcome?.answer == .synced && synced.outcome?.landing != nil)

    let made = model(try workspace())
    await atTheBeginning(made, .connected(.iCloud))
    await made.beginEmpty()
    storage.lacksPhrase = false
    await made.phraseClosed()
    #expect(made.outcome?.answer == .synced)
  }

  @Test("should go on after an import only when it brought pages, and open the page it led to")
  func shouldGoOnAfterAnImport() async throws {
    let workspace = try workspace()
    let model = model(workspace)
    await atTheBeginning(model)
    #expect(await model.mayAdd())
    await model.pagesMayHaveCome()
    #expect(model.stage == .beginning && model.outcome == nil)
    let page = try await PageWrites(workspace).createPage(PageDraft(title: "Imported"), in: .workspace).page
    model.land(on: page)
    await model.pagesMayHaveCome()
    #expect(model.outcome == OnboardingModel.Outcome(answer: .local, landing: page))
  }

  @Test("should read what sync says, and take nothing but a clean end for the end")
  func shouldReadTheStatus() {
    #expect(OnboardingSync.reading(.upToDate, phase: nil) == .settled)
    #expect(OnboardingSync.reading(.syncing, phase: nil) == .looking)
    #expect(OnboardingSync.reading(.off, phase: .detached) == .off)
    #expect(OnboardingSync.reading(.off, phase: nil) == .looking)
    #expect(OnboardingSync.reading(.attentionNeeded(.awaitingKey), phase: nil) == .needsKey)
    #expect(OnboardingSync.reading(.attentionNeeded(.keysMissing(replicas: [])), phase: nil) == .needsKey)
    #expect(OnboardingSync.reading(.attentionNeeded(.quotaFull), phase: nil) == .stuck)
    #expect(OnboardingSync.reading(.attentionNeeded(.deleteRefused), phase: nil) == .settled)
    #expect(OnboardingSync.reading(.attentionNeeded(.storageUnreachable), phase: nil) == .stuck)
  }
}

@MainActor
@Suite("Onboarding with sync", TestTimeLimit.standard)
struct OnboardingSyncTests {
  @Test("should bring a second device's workspace in before anything is offered, and never add to it")
  func shouldOpenTheSecondDevicesWorkspace() async throws {
    let phone = try WorkspaceWorld()
    let first = try await phone.open()
    let onboarding = try #require(phone.holder.services).onboarding
    onboarding.start()
    try await phone.attach()
    await onboarding.stored(.connected(.localFolder))
    await onboarding.look()
    #expect(onboarding.stage == .beginning)
    await onboarding.addStarterPages()
    #expect(onboarding.stage == .phrase, "no phrase was made for this storage")
    onboarding.skipPhrase()
    #expect(onboarding.outcome?.answer == .synced)
    await phone.sync.runtime?.changeNotice()
    let titles = try await WorkspaceWorld.pages(first)

    let mac = try WorkspaceWorld(beside: phone)
    let second = try await mac.open()
    let other = try #require(mac.holder.services).onboarding
    other.start()
    try await mac.attach()
    await other.stored(.connected(.localFolder))
    await other.look()
    other.skipPhrase()
    #expect(other.outcome == OnboardingModel.Outcome(answer: .synced, landing: nil))
    #expect(try await WorkspaceWorld.pages(second) == titles)
    await phone.end()
    await mac.end()
  }

  @Test("should wait for the key of a workspace that is there already, offering nothing to add beside it")
  func shouldWaitForTheKey() async throws {
    let phone = try WorkspaceWorld()
    let first = try await phone.open()
    try await phone.attach()
    try await PageWrites(first).createPage(PageDraft(title: "Diary"), in: .workspace)
    await phone.sync.runtime?.changeNotice()

    let mac = try WorkspaceWorld(beside: phone)
    let second = try await mac.open()
    let onboarding = try #require(mac.holder.services).onboarding
    onboarding.start()
    try await mac.attach(withKey: false)
    await onboarding.stored(.connected(.localFolder))
    await onboarding.look()
    #expect(onboarding.stage == .arriving && onboarding.arrival == .needsKey && onboarding.outcome == nil)
    mac.keychain.deliver()
    await mac.sync.runtime?.keysImported()
    await onboarding.look()
    onboarding.skipPhrase()
    #expect(onboarding.outcome == OnboardingModel.Outcome(answer: .synced, landing: nil))
    #expect(try await WorkspaceWorld.pages(second) == ["Diary"])
    await phone.end()
    await mac.end()
  }

  @Test("should leave an empty workspace empty while the app keeps it in order, so that a backup still comes back exactly")
  func shouldStayEmptyWhileTheAppRuns() async throws {
    let world = try WorkspaceWorld(syncs: false)
    let workspace = try await world.open()
    let services = try #require(world.holder.services)
    services.upkeep.beginSteps()
    try await LibraryBench.until { services.upkeep.status.lastRun != nil && services.library.tree != nil }
    #expect(try await BackupRestorer(workspace).isEmpty())
    await world.end()
  }

  @Test("should ask again only when a synced workspace and its storage are both lost")
  func shouldAskAgainWhenAllIsLost() async throws {
    let world = try WorkspaceWorld()
    let workspace = try await world.open()
    let answer = { world.defaults.string(forKey: OnboardingAnswer.key) }
    world.defaults.set("local", forKey: OnboardingAnswer.key)
    await OnboardingAnswer.askAgainIfLost(workspace, sync: world.sync, defaults: world.defaults)
    #expect(answer() == "local")
    world.defaults.set("synced", forKey: OnboardingAnswer.key)
    try await world.attach()
    await OnboardingAnswer.askAgainIfLost(workspace, sync: world.sync, defaults: world.defaults)
    #expect(answer() == "synced")
    try await world.sync.runtime?.detach()
    let page = try await PageWrites(workspace).createPage(PageDraft(title: "Diary"), in: .workspace).page
    await OnboardingAnswer.askAgainIfLost(workspace, sync: world.sync, defaults: world.defaults)
    #expect(answer() == "synced", "a workspace that holds something is shown as it is")
    _ = page
    await world.end()

    let lost = try WorkspaceWorld()
    let empty = try await lost.open()
    lost.defaults.set("synced", forKey: OnboardingAnswer.key)
    await OnboardingAnswer.askAgainIfLost(empty, sync: lost.sync, defaults: lost.defaults)
    #expect(lost.defaults.string(forKey: OnboardingAnswer.key) == nil)
    await lost.end()
  }
}
