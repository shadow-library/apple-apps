import AccrueCore
import CoreTransferable
import Foundation
import ShadowAppShell
import ShadowCore
import ShadowStore
import ShadowSync
import ShadowSyncRuntime
import Synchronization
import Testing

@testable import Accrue

@MainActor
@Suite("AccrueExporter", TestTimeLimit.standard)
struct AccrueExporterTests {
  @Test("should export every kind's records exactly as stored, and read back the same file")
  func exportsEveryKindExactly() async throws {
    let world = try DataWorld()
    defer { world.remove() }
    let opened = try await world.open()
    let fill = try await world.fill(opened)

    let file = try await AccrueExporter.file(of: opened.store, at: Date(timeIntervalSince1970: 0), appVersion: "1 (2)", receiptImages: [])
    let decoded = try JSONDecoder().decode(AccrueExportFile.self, from: try AccrueExporter.encode(file))

    #expect(decoded == file)
    #expect(file.format == "com.shadow.apps.accrue.export" && file.version == 1 && file.registryVersion == AccrueSchema.version)
    #expect(file.generatedAt == "1970-01-01T00:00:00.000Z")
    #expect(
      Set(file.kinds.map(\.kind)) == Set(AccrueSchema.registry.schemas.map(\.kind.rawValue).filter { !$0.hasPrefix("_") }), "every kind of the vault, sync's bookkeeping left out")
    let expense = try #require(entries(of: "ac_expense", in: decoded).first { $0.key == fill.expense.uuidString.lowercased() })
    #expect(expense.fields?["amount_minor"] == .int(DataWorld.amountMinor))
    let removed = try #require(entries(of: "ac_expense", in: decoded).first { $0.key == fill.removedExpense.uuidString.lowercased() })
    #expect(removed.fields?["removed"] == .bool(true), "a removed record is exported with its flag")
    let refunds = entries(of: "ac_expense_change", in: decoded)
    #expect(Set(refunds.map(\.key)) == Set(fill.refunds.map { $0.uuidString.lowercased() }))
    #expect(refunds.allSatisfy { $0.fields == nil && $0.item != nil && $0.clock.flatMap { HLCTimestamp($0) } != nil }, "an appended item keeps its clock")
    try await expectMatches(decoded, opened.store)
  }

  @Test("should zip the file with the receipt images this device holds and list the ones it lacks")
  func archivesWithImages() async throws {
    let world = try DataWorld()
    defer { world.remove() }
    let opened = try await world.open()
    let fill = try await world.fill(opened)

    let first = try await AccrueExporter.archive(of: opened.store, at: Date(), appVersion: "1", into: world.exports)
    let archive = try await AccrueExporter.archive(of: opened.store, at: Date(), appVersion: "1", into: world.exports)

    let bytes = try Data(contentsOf: archive.url)
    #expect(bytes.starts(with: [0x50, 0x4B, 0x03, 0x04]), "a zip archive")
    let names = String(decoding: bytes, as: UTF8.self)
    #expect(names.contains("accrue-export.json"))
    #expect(names.contains("receipts/\(fill.heldBlob.description).jpeg"))
    #expect(archive.missingImages == 1)
    #expect(archive.url.pathExtension == "zip")
    let waiting = try FileManager.default.contentsOfDirectory(at: world.exports.directory, includingPropertiesForKeys: nil)
    #expect(waiting.map(\.lastPathComponent) == [archive.fileName], "one archive waits at a time and the working folder is gone")
    #expect(first.url == archive.url)
  }

  private func entries(of kind: String, in file: AccrueExportFile) -> [AccrueExportFile.Entry] {
    file.kinds.filter { $0.kind == kind }.flatMap(\.entries)
  }

  private func expectMatches(_ file: AccrueExportFile, _ store: VaultStore) async throws {
    for kind in file.kinds {
      let entityKind = try #require(EntityKind(kind.kind))
      let states = try await store.read { transaction in try transaction.states(ofKind: entityKind, scope: .vault) }
      #expect(states.count == kind.entries.count)
      for (ref, state) in states {
        let entry = try #require(kind.entries.first { $0.key == ref.key.rawValue })
        switch state {
        case .record(let record): #expect(entry.fields == Dictionary(uniqueKeysWithValues: record.fields.map { ($0.key.value, $0.value.value) }))
        case .appended(let appended): #expect(entry.item == appended.item)
        case .revisioned, .purged: Issue.record("an entity no export holds was exported")
        }
      }
    }
  }
}

@MainActor
@Suite("ExportModel", TestTimeLimit.standard)
struct ExportModelTests {
  @Test("should count what the export covers, prepare an archive and clear it")
  func preparesAndClears() async throws {
    let world = try DataWorld()
    defer { world.remove() }
    let opened = try await world.open()
    try await world.fill(opened)
    let model = ExportModel(context: AccrueScreenContext(opened), exports: world.exports)

    await model.load()
    guard case .loaded(let contents) = model.contents else {
      Issue.record("the contents were not counted")
      return
    }
    #expect(contents.count(.expenses) == 1, "the removed expense is not counted")
    #expect(contents.count(.receipts) == 2 && contents.count(.budgets) == 0)

    await model.prepare()
    let url = try #require(model.file?.url)
    #expect(FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))

    model.clear()
    #expect(model.stage == .idle && model.file == nil)
    #expect(!FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
  }

  @Test("should remove the waiting archive when the screen goes, including one that finishes after it went")
  func removesTheArchiveOnLeaving() async throws {
    let world = try DataWorld()
    defer { world.remove() }
    let opened = try await world.open()
    let model = ExportModel(context: AccrueScreenContext(opened), exports: world.exports)
    await model.prepare()
    let url = try #require(model.file?.url)

    model.disappeared()
    #expect(model.stage == .idle)
    #expect(!FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))

    await model.prepare()
    #expect(model.stage == .idle, "prepared while the screen was gone")
    #expect(!FileManager.default.fileExists(atPath: world.exports.directory.path(percentEncoded: false)))

    model.appeared()
    await model.prepare()
    #expect(model.file != nil)
  }

  @Test("should report an archive that could not be written and change nothing")
  func reportsAFailedArchive() async throws {
    let world = try DataWorld()
    defer { world.remove() }
    let opened = try await world.open()
    try await world.fill(opened)
    let blocker = world.directory.appending(path: "blocker")
    try Data().write(to: blocker)
    let model = ExportModel(context: AccrueScreenContext(opened), exports: AccrueExports(directory: blocker.appending(path: "Exports")))

    await model.prepare()

    guard case .failed(let error) = model.stage else {
      Issue.record("expected a failure, got \(model.stage)")
      return
    }
    #expect(error.detail == "accrue_export.file")
    #expect(try await opened.store.read { transaction in try ExpenseRecord.listing(in: transaction).entries.count } == 2)
  }
}

@MainActor
@Suite("AccrueVaultDeletion", TestTimeLimit.standard)
struct AccrueVaultDeletionTests {
  @Test("should stop sync, withdraw reminders, erase the store, blobs and defaults, and open an empty vault that needs onboarding")
  func deletesEverythingOnThisDevice() async throws {
    let world = try DataWorld()
    defer { world.remove() }
    let opened = try await world.open()
    let fill = try await world.fill(opened)
    try await world.attach(opened)
    let blobFile = try #require(try await VaultBlobs(store: opened.store).localURL(of: fill.heldBlob))
    let ours = Reminder.identifierPrefix
    world.notifications.foreign = ["\(ours)pending", "other.app.pending"]
    world.notifications.delivered = ["\(ours)delivered": [:], "other.app.delivered": [:]]
    for key in ["welcome.seen", "reminders.on-this-device", "ai.settings.v1", "sync.recovery-recipient.v"] {
      world.defaults.set("x", forKey: "com.shadow.apps.accrue.\(key)")
    }
    world.defaults.set("x", forKey: "other.app.key")
    world.rates.setFetching(false)
    _ = try await AccrueExporter.archive(of: opened.store, at: Date(), appVersion: "1", into: world.exports)
    let uploaded = try await world.storage.listAll(prefix: "").count

    let deletion = world.deletion()
    try await deletion.delete()

    #expect(deletion.notice == .erased)
    let reopened = try #require(world.vault.opened)
    #expect(reopened.store !== opened.store)
    #expect(try await reopened.store.read { transaction in try ExpenseRecord.listing(in: transaction).entries }.isEmpty)
    #expect(!FileManager.default.fileExists(atPath: blobFile.path(percentEncoded: false)))
    #expect(!FileManager.default.fileExists(atPath: world.exports.directory.path(percentEncoded: false)))

    #expect(try world.locations.load() == .turnedOff(.disconnected), "a later launch never attaches the old location on its own")
    try await TestClock.until("sync is off for the new vault") { world.runtimes.status == .off }
    #expect(try await world.storage.listAll(prefix: "").count == uploaded, "what sync sent stays at the location")

    try await TestClock.until("the reminders are withdrawn") {
      world.notifications.foreign == ["other.app.pending"] && Set(world.notifications.delivered.keys) == ["other.app.delivered"]
    }
    let kept = world.defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("com.shadow.apps.accrue.") || $0 == "other.app.key" }.sorted()
    #expect(kept == ["com.shadow.apps.accrue.ai.settings.v1", "com.shadow.apps.accrue.sync.recovery-recipient.v", "other.app.key"])
    #expect(world.rates.isFetching, "\"Fetch exchange rates\" is back to its default with the cleared defaults")

    let gate = OnboardingGate()
    let task = Task { await gate.run(store: reopened.store) }
    defer { task.cancel() }
    try await TestClock.until("the gate's first read") { gate.state != .checking }
    #expect(gate.state == .needed)
    await world.runtimes.shutDown()
  }

  @Test("should erase nothing when sync cannot be turned off")
  func keepsEverythingWhenSyncStays() async throws {
    let world = try DataWorld()
    defer { world.remove() }
    let opened = try await world.open()
    let fill = try await world.fill(opened)
    try await world.attach(opened)
    let blobFile = try #require(try await VaultBlobs(store: opened.store).localURL(of: fill.heldBlob))
    world.notifications.delivered = ["\(Reminder.identifierPrefix)delivered": [:]]
    world.defaults.set("x", forKey: "com.shadow.apps.accrue.reminders.on-this-device")
    let attached = try world.locations.load()
    try world.lock("Sync")
    let deletion = world.deletion()

    await #expect(throws: VaultDeletionError.self) { try await deletion.delete() }

    #expect(world.vault.opened?.store === opened.store)
    #expect(try await opened.store.read { transaction in try ExpenseRecord.listing(in: transaction).entries.count } == 2)
    #expect(FileManager.default.fileExists(atPath: blobFile.path(percentEncoded: false)))
    #expect(world.defaults.string(forKey: "com.shadow.apps.accrue.reminders.on-this-device") == "x")
    #expect(Set(world.notifications.delivered.keys) == ["\(Reminder.identifierPrefix)delivered"])
    #expect(try world.locations.load() == attached)
    #expect(world.runtimes.runtime != nil && world.runtimes.status == .upToDate, "sync goes on")
    #expect(deletion.notice == nil && world.vaultChanges == 0)
    await world.runtimes.shutDown()
  }

  @Test("should say the deletion is incomplete when the store's directory stays, and still open the vault and forget the defaults")
  func reportsAnIncompleteErasure() async throws {
    let world = try DataWorld()
    defer { world.remove() }
    let opened = try await world.open()
    try await world.fill(opened)
    world.defaults.set("x", forKey: "com.shadow.apps.accrue.reminders.on-this-device")
    try world.lock("Vaults")
    let deletion = world.deletion()

    try await deletion.delete()

    #expect(deletion.notice == .incomplete(code: "accrue_deletion.erase_failed"))
    let reopened = try #require(world.vault.opened)
    #expect(reopened.store !== opened.store)
    #expect(world.vaultChanges == 1)
    #expect(world.defaults.object(forKey: "com.shadow.apps.accrue.reminders.on-this-device") == nil)
  }

  @Test("should report the outcome once the vault has closed and run the app's vault change")
  func reportsTheOutcome() async throws {
    let world = try DataWorld()
    defer { world.remove() }
    _ = try await world.open()
    let deletion = world.deletion()

    try await deletion.delete()

    #expect(deletion.notice == .erased)
    #expect(world.vaultChanges == 1)
  }

  @Test("should erase nothing when the vault is not open or its location cannot be named")
  func refusesWithoutTouchingAnything() async throws {
    let world = try DataWorld()
    defer { world.remove() }
    world.defaults.set("x", forKey: "com.shadow.apps.accrue.reminders.on-this-device")

    await #expect(throws: VaultDeletionError.notOpen) { try await world.deletion().delete() }

    let opened = try await world.open()
    try await world.fill(opened)
    let deletion = world.deletion { () throws(AccrueVaultOpenError) -> AccrueVaultLocation in throw .locationUnavailable("no support directory") }
    await #expect(throws: VaultDeletionError.locationUnavailable("accrue_vault.location_unavailable")) { try await deletion.delete() }

    #expect(world.vault.opened?.store === opened.store)
    #expect(try await opened.store.read { transaction in try ExpenseRecord.listing(in: transaction).entries.count } == 2)
    #expect(world.defaults.string(forKey: "com.shadow.apps.accrue.reminders.on-this-device") == "x")
    #expect(deletion.notice == nil)
  }
}

@MainActor
@Suite("DeleteVaultModel", TestTimeLimit.quick)
struct DeleteVaultModelTests {
  private func model() throws -> DeleteVaultModel {
    DeleteVaultModel(context: try AccrueScreenContext.inMemory())
  }

  @Test("should reach the last question only with both statements ticked and the word typed")
  func confirmsStepByStep() throws {
    let model = try model()

    model.setAcknowledged(.permanent, true)
    model.continueToConfirmation()
    #expect(model.stage == .acknowledging)

    model.setAcknowledged(.exported, true)
    model.continueToConfirmation()
    #expect(model.stage == .confirming)

    model.typed = "delete"
    model.askToDelete()
    #expect(!model.isAskingToDelete)

    model.typed = " DELETE "
    model.askToDelete()
    #expect(model.isAskingToDelete)
  }

  @Test("should delete nothing when the last question is answered with Keep my data or the flow is stopped")
  func cancelledConfirmationDeletesNothing() async throws {
    let world = try DataWorld()
    defer { world.remove() }
    let opened = try await world.open()
    try await world.fill(opened)
    let model = DeleteVaultModel(context: AccrueScreenContext(opened))
    let deletion = world.deletion()
    model.setAcknowledged(.permanent, true)
    model.setAcknowledged(.exported, true)
    model.continueToConfirmation()
    model.typed = "DELETE"
    model.askToDelete()

    model.isAskingToDelete = false
    model.askToStop()
    model.stop()
    await model.delete { () throws(VaultDeletionError) in try await deletion.delete() }

    #expect(model.stage == .acknowledging && model.stopped)
    #expect(model.acknowledged.isEmpty && model.typed.isEmpty)
    #expect(world.vault.opened?.store === opened.store)
    #expect(try await opened.store.read { transaction in try ExpenseRecord.listing(in: transaction).entries.count } == 2)
    #expect(world.vaultChanges == 0 && deletion.notice == nil)
  }

  @Test("should bring the confirmation back with the reason when the deletion erased nothing")
  func showsARefusal() async throws {
    let model = try model()
    model.setAcknowledged(.permanent, true)
    model.setAcknowledged(.exported, true)
    model.continueToConfirmation()
    model.typed = "DELETE"
    var calls = 0

    await model.delete { () throws(VaultDeletionError) in
      calls += 1
      throw .syncNotStopped(.deviceLocked)
    }

    #expect(calls == 1)
    #expect(model.stage == .confirming)
    #expect(model.failure?.detail == SyncStartupError.deviceLocked.code)
  }
}

@Suite("AccrueDeviceDefaults", TestTimeLimit.quick)
struct AccrueDeviceDefaultsTests {
  @Test("should remove Shadow Accrue's own keys and keep the shell's AI and sync keys and other apps' keys")
  func forgetsOnlyAccrueKeys() throws {
    let suite = "AccrueDeviceDefaultsTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
    for key in ["com.shadow.apps.accrue.reminders.on-this-device", "com.shadow.apps.accrue.ai.settings.v1", "com.shadow.apps.accrue.sync.recovery-offer-declined.v", "other"] {
      defaults.set(true, forKey: key)
    }

    let removed = AccrueDeviceDefaults(defaults: defaults).forget()

    #expect(removed == ["com.shadow.apps.accrue.reminders.on-this-device"])
    #expect(defaults.object(forKey: "com.shadow.apps.accrue.ai.settings.v1") != nil)
    #expect(defaults.object(forKey: "com.shadow.apps.accrue.sync.recovery-offer-declined.v") != nil)
    #expect(defaults.object(forKey: "other") != nil)
  }

  @Test("should keep the welcome per device and forget it with the vault, so a vault set up again is welcomed again")
  func forgetsTheWelcome() throws {
    let suite = "AccrueDeviceDefaultsTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
    let welcome = AccrueWelcomeRecord(defaults: defaults)
    #expect(!welcome.isSeen)

    welcome.markSeen()
    #expect(welcome.isSeen)
    #expect(AccrueDeviceDefaults(defaults: defaults).forget() == [AccrueWelcomeRecord.key])

    #expect(!welcome.isSeen)
  }
}

@Suite("ExportArchiveFile", TestTimeLimit.quick)
struct ExportArchiveFileTests {
  @Test("should offer the archive's own file name when saved")
  func shouldOfferTheArchivesFileName() throws {
    let url = URL(fileURLWithPath: "/tmp/accrue-export-20260101.zip")

    let provider = NSItemProvider()
    provider.register(ExportArchiveFile(url: url))

    #expect(provider.suggestedName == "accrue-export-20260101.zip")
  }
}
