import Foundation
import ShadowCore
import ShadowStore
import ShadowTestSupport
import Testing

@testable import ShadowSync

private let vault = VaultChangeWorld.first

/// A phone that has everything of a vault at one storage, and another copy of the vault, which holds of the phone's only what it sent first.
private struct TwoCopies {
  var world: VaultChangeWorld
  let phone: VaultStore
  let one: any StorageProvider
  let other: any StorageProvider

  /// `keepingFirst` false: the other copy has nothing of the phone.
  static func make(keepingFirst: Bool = false, crashAt step: SyncUploadStep? = nil) async throws -> TwoCopies {
    let world = VaultChangeWorld()
    let (one, other) = (try world.storage(vault), InMemoryStorageProvider())
    let store = try world.open("phone")
    let phone = try await world.started(store, as: "phone", to: vault)
    try await phone.writeNotes(3)
    _ = try await phone.uploaded()
    let tablet = try await world.joined("tablet", to: vault)
    try await tablet.store.setNote("tablet", "written on the tablet")
    _ = try await tablet.uploaded()
    for object in try await one.listAll(prefix: "") where keepingFirst || !object.key.hasPrefix(VaultPath.replicaPrefix(store.replica)) {
      _ = try await other.put(object.key, data: try await one.get(object.key), condition: .ifAbsent)
    }
    try await store.setNote("late", "sent to one copy only")
    _ = try await phone.engine.sync()
    if let step {
      try await store.setNote("crashed", "not known to have been sent")
      let crashed = try world.attached(store, as: "phone", to: vault, crashAt: step)
      _ = try await crashed.engine.start()
      await #expect(throws: SyncError.self) { try await crashed.engine.upload() }
    }
    return TwoCopies(world: world, phone: store, one: one, other: other)
  }

  /// What the runtime does when the owner attaches the phone to the other copy, after disconnecting it, which clears its marker, or not.
  mutating func attachToOther(
    disconnected: Bool = true, crashAt step: SyncUploadStep? = nil, lifecycleCrashAt lifecycleStep: ReplicaLifecycleStep? = nil
  ) async throws -> SyncHarness {
    try await attachAgain(disconnected: disconnected)
    world.storages[vault] = other
    return try relaunched(crashAt: step, lifecycleCrashAt: lifecycleStep)
  }

  func attachAgain(disconnected: Bool) async throws {
    if disconnected { try DeviceMarker(store: world.keychain.device("phone").store(service: "marker", scope: .device)).clear(vault: vault) }
    try await SyncEngine.prepareAttach(of: phone)
  }

  func relaunched(crashAt step: SyncUploadStep? = nil, lifecycleCrashAt lifecycleStep: ReplicaLifecycleStep? = nil) throws -> SyncHarness {
    try world.attached(phone, as: "phone", to: vault, configuration: SyncConfiguration(maximumSegmentLines: 2), crashAt: step, lifecycleCrashAt: lifecycleStep)
  }

  func files(at provider: any StorageProvider) async throws -> [ObjectKey: Data] {
    var files: [ObjectKey: Data] = [:]
    for object in try await provider.listAll(prefix: "") { files[object.key] = try await provider.get(object.key) }
    return files
  }

  func isNoted() async throws -> Bool {
    try await phone.read { try ReplicaAttachTable.attached(in: $0.database) } != nil
  }

  /// A device new to the vault reads all of the phone's notes from the other copy.
  func expectWhole() async throws {
    #expect(try await world.joined("laptop", to: vault).content() == phone.content())
    #expect(try await !isNoted())
  }
}

@Suite("Another copy of a vault", TestTimeLimit.standard)
struct SyncVaultCopyTests {
  @Test("should send everything it holds as a new replica when it is attached to a copy that lacks what it sent", arguments: [false, true], [false, true])
  func shouldSendEverythingToAnotherCopy(keepingFirst: Bool, disconnected: Bool) async throws {
    var copies = try await TwoCopies.make(keepingFirst: keepingFirst)
    let (left, content) = (copies.phone.replica, try await copies.phone.content())
    let one = try await copies.files(at: copies.one)
    #expect(try await copies.phone.pendingChanges(limit: 1).isEmpty)

    let phone = try await copies.attachToOther(disconnected: disconnected)
    #expect(try await phone.engine.start() == (disconnected ? .reminted(from: left, reason: .markerMissing) : .alreadyRunning))
    _ = try await phone.engine.sync()

    #expect(copies.phone.replica != left)
    #expect(try await phone.directory().isRetired(left))
    #expect(try await phone.content() == content)
    try await copies.expectWhole()
    #expect(try await copies.files(at: copies.one) == one, "the copy it left stays as it was")
    #expect(try await phone.engine.upload() == .nothingToUpload)
  }

  @Test("should send nothing again when it is attached to the copy it sent everything to", arguments: [false, true])
  func shouldSendNothingAgainWhereItSentAll(disconnected: Bool) async throws {
    let copies = try await TwoCopies.make()
    let (left, sent) = (copies.phone.replica, try await copies.world.sent(to: vault))
    try await copies.attachAgain(disconnected: disconnected)

    let phone = try copies.relaunched()
    _ = try await phone.engine.start()
    _ = try await phone.engine.sync()

    #expect((copies.phone.replica == left) == !disconnected)
    let again = try await copies.world.sent(to: vault).filter { record in !sent.contains(record) }
    #expect(again.allSatisfy { $0.entity == SyncKernelSchema.replicaKind }, "only its new name goes out")
    #expect(try await !copies.isNoted())
  }

  @Test("should compare what it sent before it was disconnected twice without syncing in between")
  func shouldRememberTheFirstOfTwoAttaches() async throws {
    var copies = try await TwoCopies.make()
    try await copies.attachAgain(disconnected: true)
    _ = try await copies.relaunched().engine.start()

    let phone = try await copies.attachToOther()
    _ = try await phone.engine.start()
    _ = try await phone.engine.sync()

    try await copies.expectWhole()
  }

  @Test("should be done with the note once it goes on in another vault")
  func shouldSettleInAnotherVault() async throws {
    let copies = try await TwoCopies.make()
    try await copies.attachAgain(disconnected: true)

    let phone = try copies.world.attached(copies.phone, as: "phone", to: VaultChangeWorld.second)
    _ = try await phone.engine.start()
    let entered = copies.phone.replica
    _ = try await phone.engine.sync()

    #expect(copies.phone.replica == entered, "what it sent to the first vault says nothing here")
    #expect(try await !copies.isNoted())
  }

  @Test("should finish the upload to the other copy interrupted after any step", arguments: SyncUploadStep.allCases)
  func shouldFinishTheUploadAfterACrash(_ step: SyncUploadStep) async throws {
    var copies = try await TwoCopies.make()
    let crashed = try await copies.attachToOther(crashAt: step)
    _ = try await crashed.engine.start()
    await #expect(throws: SyncError.self) { try await crashed.engine.upload() }

    let phone = try copies.relaunched()
    _ = try await phone.engine.start()
    _ = try await phone.engine.sync()

    try await copies.expectWhole()
  }

  @Test(
    "should send everything after the re-mint at the other copy was interrupted",
    arguments: [ReplicaLifecycleStep.remintPrepared, .remintMoved, .remintDeclared, .remintMarked])
  func shouldFinishTheRemintAfterACrash(_ step: ReplicaLifecycleStep) async throws {
    var copies = try await TwoCopies.make()
    let crashed = try await copies.attachToOther(disconnected: false, lifecycleCrashAt: step)
    _ = try await crashed.engine.start()
    await #expect(throws: SyncError.self) { try await crashed.engine.upload() }

    let phone = try copies.relaunched()
    _ = try await phone.engine.start()
    _ = try await phone.engine.sync()

    try await copies.expectWhole()
  }

  @Test("should leave no gap at the other copy when an upload to the first was interrupted after any step", arguments: SyncUploadStep.allCases, [false, true])
  func shouldNotContinueAnInterruptedUploadElsewhere(_ step: SyncUploadStep, disconnected: Bool) async throws {
    var copies = try await TwoCopies.make(crashAt: step)
    let left = copies.phone.replica

    let phone = try await copies.attachToOther(disconnected: disconnected)
    _ = try await phone.engine.start()
    _ = try await phone.engine.sync()

    #expect(try await copies.other.listAll(prefix: VaultPath.replicaPrefix(left)).isEmpty)
    #expect(try await phone.store.noteTitles()["crashed"] != nil)
    try await copies.expectWhole()
  }

  @Test("should keep a notice its owner chose to ignore through the re-mint at another copy")
  func shouldKeepIgnoringANotice() async throws {
    var copies = try await TwoCopies.make()
    let phone = try await copies.attachToOther()
    _ = try await phone.engine.start()
    try await copies.phone.write { transaction in
      try SyncMoveNoticeTable.save(Data("notice".utf8), for: vault, at: 1, in: transaction.database)
      try SyncMoveNoticeTable.ignore(vault, in: transaction.database)
    }
    _ = try await phone.engine.upload()

    #expect(try await !copies.isNoted())
    #expect(try await copies.phone.read { try SyncMoveNoticeTable.load(vault, in: $0.database)?.ignored } == true)
  }

  @Test("should forget a move notice it only read when it is attached anew, and keep one its owner chose to ignore")
  func shouldForgetReadNotices() async throws {
    let store = try SyncFixture.open()
    let (read, ignored) = (VaultChangeWorld.first, VaultChangeWorld.second)
    try await store.write { transaction in
      for vault in [read, ignored] { try SyncMoveNoticeTable.save(Data("notice".utf8), for: vault, at: 1, in: transaction.database) }
      try SyncMoveNoticeTable.ignore(ignored, in: transaction.database)
    }
    #expect(try await store.read { try SyncMoveNoticeTable.refusesUploads(read, in: $0.database) })

    try await SyncEngine.prepareAttach(of: store)

    #expect(try await store.read { try SyncMoveNoticeTable.load(read, in: $0.database) } == nil)
    #expect(try await store.read { try SyncMoveNoticeTable.load(ignored, in: $0.database)?.ignored } == true)
  }
}
