import AccrueCore
import Foundation
import ShadowCore
import ShadowStore
import Synchronization
import Testing

@testable import Accrue

@MainActor
@Suite("ReminderScheduler", TestTimeLimit.standard)
struct ReminderSchedulerTests {
  private static let otherApp = "com.shadow.apps.accrue.other-request"

  @Test("should schedule the plan in the owner's words and remove only its own requests that left it")
  func schedulesThePlan() async throws {
    let world = try await ReminderWorld()
    let music = try await world.subscription("Music")
    let stale = Reminder.identifierPrefix + "stale"
    world.fake.foreign = [Self.otherApp]
    world.fake.pending[stale] = ReminderRequest(identifier: stale, title: "", body: "", fireAt: Date(), thread: "", userInfo: [:])

    world.start()
    defer { world.stop() }

    try await world.until("the reminder") { $0.requests(music).count == 1 && $0.pending[stale] == nil }
    #expect(world.fake.foreign == [Self.otherApp], "another request of the app stays")
    let request = try #require(world.fake.requests(music).first)
    #expect(request.title == "Music")
    #expect(request.fireAt == TestClock.date(day: 2, minute: 540), "nine in the morning in the device's zone, the day before the charge")
    #expect(request.body == ReminderCopy.subscriptionBody(dueOn: TestClock.day(3), lead: .oneDay, amount: ReminderWorld.amount, locale: .current))
    #expect(request.userInfo == ["subscription": music.uuidString.lowercased(), "due": TestClock.day(3).isoString])
    #expect(request.thread == ReminderCopy.thread)
    #expect(world.fake.authorizationRequests == 0, "already allowed")
  }

  @Test("should replace a request whose words change, and withdraw it once its cycle is confirmed or its subscription is deleted")
  func followsChanges() async throws {
    let world = try await ReminderWorld()
    let music = try await world.subscription("Music")
    let rent = try await world.subscription("Rent", due: 4)
    world.start()
    defer { world.stop() }
    try await world.until("both reminders") { $0.requests(music).count == 1 && $0.requests(rent).count == 1 }

    _ = try await world.context.writer.write { _, transaction in try SubscriptionEdits.update(music, in: &transaction) { $0.name = "Radio" } }
    try await world.until("the renamed reminder") { $0.requests(music).map(\.title) == ["Radio"] }

    try await world.confirm(music, due: 3)
    try await world.until("the confirmed cycle's reminder to be withdrawn") { $0.requests(music).isEmpty }
    #expect(world.fake.requests(rent).count == 1)

    try await world.context.writer.write { _, transaction in try SubscriptionEdits.delete(rent, in: &transaction) }
    try await world.until("the deleted subscription's reminder to be withdrawn") { $0.pending.isEmpty }
  }

  @Test("should remove a shown reminder once its cycle is confirmed, and leave the others shown")
  func removesSettledShownReminders() async throws {
    let world = try await ReminderWorld()
    let music = try await world.subscription("Music")
    let rent = try await world.subscription("Rent", due: 4)
    let shown = { (name: String) in Reminder.identifierPrefix + name }
    let info = { (subscription: UUID, day: Int) in ReminderCopy.userInfo(ReminderOccurrence(subscription: subscription, dueOn: TestClock.day(day))) }
    world.fake.delivered = [
      shown("music"): info(music, 3), shown("rent"): info(rent, 4), shown("unreadable"): ["subscription": music.uuidString, "due": "today"], Self.otherApp: info(music, 3),
    ]
    world.start()
    defer { world.stop() }
    try await world.until("the reminders") { $0.pending.count == 2 }
    #expect(world.fake.delivered.count == 4, "nothing is settled yet")

    try await world.confirm(music, due: 3)

    try await world.until("the confirmed cycle's shown reminder to be removed") { $0.delivered[shown("music")] == nil }
    #expect(Set(world.fake.delivered.keys) == [shown("rent"), shown("unreadable"), Self.otherApp], "another request of the app stays shown")
  }

  @Test("should withdraw every request when the device setting is turned off, and schedule again when it is turned on")
  func followsTheDeviceSetting() async throws {
    let world = try await ReminderWorld()
    try await world.subscription("Music")
    world.fake.foreign = [Self.otherApp]
    world.start()
    defer { world.stop() }
    try await world.until("the reminder") { $0.pending.count == 1 }

    world.scheduler.setOnThisDevice(false)

    try await world.until("every reminder to be withdrawn") { $0.pending.isEmpty }
    #expect(world.fake.foreign == [Self.otherApp])
    #expect(world.defaults.defaults.object(forKey: ReminderDeviceSetting.key) as? Bool == false)
    #expect(ReminderDeviceSetting(defaults: world.defaults.defaults, remindsByDefault: true).isOn == false, "the choice outlives the scheduler")

    world.scheduler.setOnThisDevice(true)

    try await world.until("the reminder to come back") { $0.pending.count == 1 }
  }

  @Test("should stay quiet where reminders are off by default, without asking for permission")
  func staysQuietByDefault() async throws {
    let world = try await ReminderWorld(remindsByDefault: false)
    world.fake.status = .notDetermined
    try await world.subscription("Music")
    world.start()
    defer { world.stop() }

    try await Task.sleep(for: .milliseconds(300))
    #expect(!world.scheduler.isOnThisDevice)
    #expect(world.fake.pending.isEmpty && world.fake.authorizationRequests == 0)

    world.scheduler.setOnThisDevice(true)

    try await world.until("the reminder once allowed") { $0.pending.count == 1 }
    #expect(world.fake.authorizationRequests == 1)
    #expect(world.scheduler.authorization == .allowed)
  }

  @Test("should never ask for permission by itself, as after a restore, ask from the card that explains it, and catch up once allowed in Settings")
  func asksForPermission() async throws {
    let world = try await ReminderWorld()
    world.fake.status = .notDetermined
    world.fake.grants = false
    world.start()
    defer { world.stop() }
    try await world.until("the empty plan's permission state") { _ in world.scheduler.authorization == .notDetermined }
    #expect(!world.scheduler.awaitsPermission, "nothing to remind of")

    try await world.subscription("Music")

    try await world.until("the reminder waiting for permission") { _ in world.scheduler.awaitsPermission }
    #expect(world.fake.authorizationRequests == 0 && world.fake.pending.isEmpty)

    world.scheduler.askForPermission()

    try await world.until("the refusal") { _ in world.scheduler.authorization == .denied }
    #expect(world.fake.authorizationRequests == 1)
    #expect(world.fake.pending.isEmpty && !world.scheduler.awaitsPermission)

    world.fake.status = .allowed
    world.center.post(name: ReminderWorld.activated, object: nil)

    try await world.until("the reminder after returning from Settings") { $0.pending.count == 1 }
    #expect(world.fake.authorizationRequests == 1, "a decided permission is never asked again")
  }

  @Test("should keep at most its limit pending, the soonest first, and report the rest as left out")
  func reportsOmitted() async throws {
    let world = try await ReminderWorld(limit: 1)
    let soonest = try await world.subscription("Music")
    try await world.subscription("Rent", due: 4)
    try await world.subscription("Gym", due: 5)
    world.start()
    defer { world.stop() }

    try await world.until("the capped plan") { $0.pending.count == 1 && world.scheduler.omitted == 2 }
    #expect(world.fake.requests(soonest).count == 1)
    #expect(world.scheduler.upcoming == 1)
  }

  @Test("should plan again in the device's new zone when it changes")
  func followsTheDeviceZone() async throws {
    let world = try await ReminderWorld()
    let music = try await world.subscription("Music")
    world.start()
    defer { world.stop() }
    try await world.until("the reminder in UTC") { $0.requests(music).map(\.fireAt) == [TestClock.date(day: 2, minute: 540)] }

    world.deviceZone.set(TestClock.berlin)
    world.center.post(name: ReminderWorld.zoneChanged, object: nil)

    try await world.until("the reminder in Berlin, the UTC one withdrawn") { $0.requests(music).map(\.fireAt) == [TestClock.date(day: 2, minute: 480)] }
  }

  @Test("should stop following a closed vault and leave its requests pending")
  func stopsWithTheVault() async throws {
    let world = try await ReminderWorld()
    let music = try await world.subscription("Music")
    world.start()
    try await world.until("the reminder") { $0.requests(music).count == 1 }

    world.scheduler.follow(nil)
    try await world.confirm(music, due: 3)
    world.center.post(name: ReminderWorld.activated, object: nil)
    try await Task.sleep(for: .milliseconds(300))

    #expect(world.fake.requests(music).count == 1)
  }

  @Test("should finish the add under way and start none from a plan that has changed, then apply the new plan")
  func appliesOnlyTheLatestPlan() async throws {
    let world = try await ReminderWorld()
    let music = try await world.subscription("Music")
    let rent = try await world.subscription("Rent", due: 4)
    world.fake.parksNextAdd = true
    world.start()
    defer { world.stop() }
    try await world.until("the first add to park") { $0.isParked }

    try await world.context.writer.write { _, transaction in try SubscriptionEdits.delete(music, in: &transaction) }
    let scheduler = world.scheduler
    try await TestClock.until("the new plan to arrive") { scheduler.upcoming == 1 }
    world.fake.release()

    try await world.until("the new plan's requests") { $0.requests(rent).count == 1 && $0.requests(music).isEmpty }
    try await Task.sleep(for: .milliseconds(200))
    let plan = try await ReminderReads.plan(
      in: world.context.store, query: try ReminderQuery(limit: ReminderScheduler.planLimit, device: TestClock.utc), now: world.clock.now())
    #expect(Set(world.fake.pending.keys) == plan.identifiers)
    #expect(world.fake.adds == 2, "the add under way and the new plan's one")
  }

  @Test("should withdraw every pending and delivered reminder when the vault is deleted, and leave other requests")
  func withdrawsAll() async throws {
    let world = try await ReminderWorld(limit: 1)
    try await world.subscription("Music")
    try await world.subscription("Rent", due: 4)
    let shown = Reminder.identifierPrefix + "shown"
    world.fake.foreign = [Self.otherApp]
    world.fake.delivered = [shown: [:], Self.otherApp: [:]]
    world.start()
    try await world.until("the reminder") { $0.pending.count == 1 }
    #expect(world.scheduler.omitted == 1 && world.scheduler.upcoming == 1)

    world.scheduler.withdrawAll()

    try await world.until("every reminder to be withdrawn") { $0.pending.isEmpty && Set($0.delivered.keys) == [Self.otherApp] }
    #expect(world.fake.foreign == [Self.otherApp])
    #expect(world.scheduler.omitted == 0 && world.scheduler.upcoming == 0)
    world.center.post(name: ReminderWorld.activated, object: nil)
    try await Task.sleep(for: .milliseconds(300))
    #expect(world.fake.pending.isEmpty, "nothing comes back until a vault is followed again")
  }
}

@MainActor
final class ReminderWorld {
  static let zoneChanged = Notification.Name("ReminderSchedulerTests.zoneChanged")
  static let activated = Notification.Name("ReminderSchedulerTests.activated")
  static let amount = MoneyAmount(amountMinor: 1_299, currency: CurrencyCode("EUR")!)

  let clock = TestClock(day: 0, minute: 300)
  let deviceZone = DeviceZone(TestClock.utc)
  let opened: AccrueOpenedVault
  let context: AccrueScreenContext
  let fake = FakeReminderNotifications()
  let defaults = ScratchDefaults()
  let center = NotificationCenter()
  let scheduler: ReminderScheduler

  init(remindsByDefault: Bool = true, limit: Int = ReminderScheduler.planLimit) async throws {
    let zone = deviceZone
    let accrue = AccrueClock(now: clock.now, deviceZone: { zone.value }, waitUntil: HeldWaits().wait)
    opened = try await AccrueVaultOpener.open(.inMemory, clock: accrue)
    context = AccrueScreenContext(opened)
    let settings = AccountSettingsRecord()
    try await context.writer.write { moment, transaction in
      try settings.create(in: &transaction)
      try BudgetEdits.create(BudgetDraft(currency: MoneyFixture.euro, period: .monthly), id: MoneyFixture.main, today: moment.today, in: &transaction)
    }
    scheduler = ReminderScheduler(
      notifications: fake, setting: ReminderDeviceSetting(defaults: defaults.defaults, remindsByDefault: remindsByDefault), limit: limit, center: center,
      restartOn: [Self.zoneChanged, Self.activated])
  }

  func start() {
    scheduler.follow(opened)
  }

  func stop() {
    scheduler.stop()
  }

  @discardableResult
  func subscription(_ name: String, due: Int = 3) async throws -> UUID {
    let record = SubscriptionRecord(
      id: UUID(), name: name, amountMinor: Self.amount.amountMinor, currency: Self.amount.currency, frequency: .known(.monthly), billingDay: TestClock.day(due).day,
      anchorOn: TestClock.day(due), category: MoneyFixture.subs, reminderEnabled: true, reminderLead: .known(.oneDay))
    _ = try await context.store.write { transaction in try record.create(in: &transaction) }
    return record.id
  }

  func confirm(_ subscription: UUID, due: Int) async throws {
    let confirmation = CycleConfirmation(subscription: subscription, billingDate: TestClock.day(due))
    try await context.writer.write { moment, transaction in
      _ = try SubscriptionCycles.confirm(confirmation, loggedAtMillis: moment.instantMillis, in: &transaction)
    }
  }

  func until(_ what: String, _ condition: @escaping (FakeReminderNotifications) -> Bool) async throws {
    let fake = fake
    try await TestClock.until(what) { condition(fake) }
  }
}

nonisolated final class DeviceZone: Sendable {
  private let zone: Mutex<TimeZone>

  init(_ zone: TimeZone) {
    self.zone = Mutex(zone)
  }

  var value: TimeZone { zone.withLock { $0 } }

  func set(_ zone: TimeZone) {
    self.zone.withLock { $0 = zone }
  }
}

@MainActor
final class FakeReminderNotifications: ReminderNotifications {
  var pending: [String: ReminderRequest] = [:]
  var foreign: Set<String> = []
  var status = ReminderAuthorization.allowed
  var delivered: [String: [String: String]] = [:]
  var grants = true
  var parksNextAdd = false
  private(set) var authorizationRequests = 0
  private(set) var adds = 0
  private var parked: CheckedContinuation<Void, Never>?

  var isParked: Bool { parked != nil }

  func release() {
    parked?.resume()
    parked = nil
  }

  func requests(_ subscription: UUID) -> [ReminderRequest] {
    pending.values.filter { $0.userInfo["subscription"] == subscription.uuidString.lowercased() }
  }

  func pendingIdentifiers() async -> Set<String> {
    Set(pending.keys).union(foreign)
  }

  func add(_ request: ReminderRequest) async throws(ReminderNotificationError) {
    if parksNextAdd {
      parksNextAdd = false
      await withCheckedContinuation { parked = $0 }
    }
    adds += 1
    pending[request.identifier] = request
  }

  func remove(_ identifiers: [String]) {
    for identifier in identifiers {
      pending[identifier] = nil
      foreign.remove(identifier)
    }
  }

  func delivered() async -> [DeliveredReminder] {
    delivered.map { DeliveredReminder(identifier: $0.key, userInfo: $0.value) }
  }

  func removeDelivered(_ identifiers: [String]) {
    for identifier in identifiers { delivered[identifier] = nil }
  }

  func authorization() async -> ReminderAuthorization {
    status
  }

  func requestAuthorization() async throws(ReminderNotificationError) -> Bool {
    authorizationRequests += 1
    status = grants ? .allowed : .denied
    return grants
  }
}
