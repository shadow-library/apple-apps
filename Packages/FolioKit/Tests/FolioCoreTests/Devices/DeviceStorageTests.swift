import Foundation
import ShadowCore
import ShadowSync
import ShadowSyncRuntime
import ShadowTestSupport
import Testing

@testable import FolioCore

/// What an owner does to the storage itself, or beside it, while devices share a workspace.
@Suite("Devices and their storage", TestTimeLimit.standard)
struct DeviceStorageTests {
  /// Devices that have the page they start with.
  private static func shared(_ count: Int = 2) async throws -> (world: DeviceWorld, page: PageID) {
    let world = try DeviceWorld(count)
    try await world.connect()
    let page = try await world[0].write("Plan", ["first", "second"])
    try await world.settle()
    return (world, page)
  }

  private static func expectAgreement(_ world: DeviceWorld, sourceLocation: SourceLocation = #_sourceLocation) async throws {
    try await world.settle()
    #expect(try await DeviceAgreement.faults(among: world.devices).isEmpty, sourceLocation: sourceLocation)
  }

  // Alone for a while

  @Test func shouldGoOnTogetherAfterSyncWasOffOnOne() async throws {
    let (world, page) = try await Self.shared()
    try await world[1].runtime.detach()
    try await world[1].setText("while off", ofLine: 0, on: page)
    let own = try await world[1].write("Own", ["alone"])
    world.advance(days: 40)
    try await world[0].setText("while the other was off", ofLine: 0, on: page)
    try await world[0].addLine("third", to: page)
    try await world[0].sync()
    world.time.advance(by: 60)
    await world[1].runtime.foreground()
    #expect(try await world[1].outline() == ["Plan", "- while off", "- second", "Own", "- alone"], "off is off")

    try await world[1].connect(to: DeviceWorld.storage)
    try await Self.expectAgreement(world)
    for device in world.devices {
      #expect(try await device.outline() == ["Plan", "- while the other was off", "- second", "- third", "Own", "- alone"])
      #expect(try await device.conflicts() == ["while off"])
    }
    try await world[0].deleteForever(own)
    try await Self.expectAgreement(world)
    #expect(try await world[1].outline().contains("Own") == false)
    await world.end()
  }

  /// Sync may be turned off because the storage is to be left, so what another device deleted while it was off is as unknown as any other change.
  @Test func shouldKeepWhatWasWrittenWhileSyncWasOffOnAPageDeletedElsewhere() async throws {
    let (world, page) = try await Self.shared()
    try await world[1].runtime.detach()
    try await world[1].setText("while off", ofLine: 0, on: page)
    try await world[0].deleteForever(page)
    try await world[0].sync()
    try await world[1].connect(to: DeviceWorld.storage)
    try await Self.expectAgreement(world)
    for device in world.devices { #expect(try await device.outline() == ["Plan", "- while off", "- second"]) }
    await world.end()
  }

  @Test func shouldJoinAWorkspaceThatHasPagesWithAnother() async throws {
    let world = try DeviceWorld(2)
    _ = try await world[0].write("Hers", ["one"])
    _ = try await world[1].write("His", ["two"])
    try await world.connect()
    try await Self.expectAgreement(world)
    #expect(try await Set(world[1].outline()) == ["Hers", "- one", "His", "- two"])
    await world.end()
  }

  // Another storage

  @Test func shouldMoveToAnotherStorageWhileTheOtherDeviceWrites() async throws {
    let (world, page) = try await Self.shared(3)
    try await world[1].setText("not sent before the move", ofLine: 0, on: page)
    #expect(try await world[0].runtime.moveVault(to: DeviceWorld.otherStorage).isMoved)
    try await world[0].setText("on the new storage", ofLine: 1, on: page)
    _ = try await world[0].write("New", ["there"])
    try await world[0].sync()

    world.time.advance(by: 60)
    for device in world.devices.dropFirst() {
      await device.runtime.foreground()
      try await device.addLine("written by \(device.name) on the way", to: page)
      guard case .vaultMoved(let notice) = await device.runtime.currentPhase else { return #expect(Bool(false), "\(device.name) saw no move") }
      #expect(notice.targetLocation?.settings == DeviceWorld.otherStorage)
      #expect(try await device.runtime.followMove(to: DeviceWorld.otherStorage).isMoved)
      world.keychain.deliver()
    }
    try await Self.expectAgreement(world)
    let outline = try await world[0].outline()
    #expect(Array(outline.prefix(3)) == ["Plan", "- not sent before the move", "- on the new storage"])
    #expect(Set(outline.dropFirst(3)) == ["- written by device-1 on the way", "- written by device-2 on the way", "New", "- there"])
    #expect(try await world[0].conflicts().isEmpty)
    await world.end()
  }

  @Test func shouldKeepADeletionAndAnEditApartAcrossAMove() async throws {
    let (world, page) = try await Self.shared()
    try await world[1].setText("not sent before the move", ofLine: 0, on: page)
    try await world[0].deleteForever(page)
    #expect(try await world[0].runtime.moveVault(to: DeviceWorld.otherStorage).isMoved)
    world.time.advance(by: 60)
    await world[1].runtime.foreground()
    #expect(try await world[1].runtime.followMove(to: DeviceWorld.otherStorage).isMoved)
    try await Self.expectAgreement(world)
    for device in world.devices { #expect(try await device.outline() == ["Plan", "- not sent before the move", "- second"]) }
    await world.end()
  }

  // A key by its words

  @Test func shouldTakePartOnceTheRecoveryPhraseBroughtTheKey() async throws {
    let world = try DeviceWorld(2)
    try await world[0].connect(to: DeviceWorld.storage)
    let page = try await world[0].write("Plan", ["first", "second"])
    try await world[0].sync()
    let holding = try await world[0].runtime.keyServices()
    let pending = holding.beginRecoveryPhrase()
    let phrase = try #require(pending.phrase)
    _ = try await holding.commitRecoveryPhrase(pending, confirming: Dictionary(uniqueKeysWithValues: pending.confirmationPositions.map { ($0, phrase.words[$0 - 1]) }))

    // The keychain brings the key to nobody here.
    let mac = world[1]
    let own = try await mac.write("Written before", ["alone"])
    await mac.runtime.start()
    guard case .found(let vault) = try await mac.runtime.discover(DeviceWorld.storage) else { return #expect(Bool(false), "no vault") }
    #expect(try await !mac.runtime.attach(DeviceWorld.storage, choice: .join(vault)).canSync)
    await mac.runtime.foreground()
    #expect(try await mac.outline() == ["Written before", "- alone"])
    let waiting = try await mac.runtime.keyServices()
    #expect(!waiting.holdsKey)
    #expect(try await waiting.recover(with: phrase).added.count == 1)
    for _ in 0..<2 {
      for device in world.devices {
        world.time.advance(by: 1)
        try await device.sync()
      }
    }
    for device in world.devices { #expect(try await Set(device.outline()) == ["Plan", "- first", "- second", "Written before", "- alone"], "\(device.name)") }
    try await mac.setText("changed on the Mac", ofLine: 0, on: page)
    try await world[0].deleteForever(own)
    try await Self.expectAgreement(world)
    #expect(try await world[0].outline() == ["Plan", "- changed on the Mac", "- second"])
    await world.end()
  }

  // Backups

  @Test func shouldCopyABackupBesideASyncedWorkspace() async throws {
    let (world, page) = try await Self.shared()
    let folder = try ArchiveFolder()
    let backup = try await BackupExporter(world[0].workspace, appVersion: "1").export(to: folder.file("a.foliobackup"))
    try await world[1].setText("since the backup", ofLine: 0, on: page)
    try await world.settle()
    _ = try await BackupRestorer(world[0].workspace).restoreAsCopy(from: backup.url, folder: "Backup")
    try await world[1].addLine("meanwhile", to: page)
    try await Self.expectAgreement(world)
    for device in world.devices {
      #expect(try await device.outline() == ["Plan", "- since the backup", "- second", "- meanwhile", "Backup", "  Plan", "  - first", "  - second"])
    }
    await world.end()
  }

  /// A new device is given the backup first and then joins the others, who went on since it was made.
  @Test func shouldBringABackupUpToDateWhenItsDeviceJoins() async throws {
    let world = try DeviceWorld(3)
    for device in world.devices.prefix(2) {
      try await device.connect(to: DeviceWorld.storage)
      world.keychain.deliver()
    }
    let (kept, deleted) = (try await world[0].write("Plan", ["first", "second"]), try await world[0].write("Old", ["gone"]))
    try await world.settle(Array(world.devices.prefix(2)))
    let folder = try ArchiveFolder()
    let backup = try await BackupExporter(world[0].workspace, appVersion: "1").export(to: folder.file("a.foliobackup"))
    world.advance(days: 1)
    try await world[1].setText("since the backup", ofLine: 0, on: kept)
    try await world[1].deleteForever(deleted)
    try await world.settle(Array(world.devices.prefix(2)))

    world.advance(days: 1)
    let new = world[2]
    #expect(try await BackupRestorer(new.workspace).restoreExactly(from: backup.url).missing.isEmpty)
    try await new.addLine("on the new device", to: kept)
    try await new.connect(to: DeviceWorld.storage)
    try await Self.expectAgreement(world)
    for device in world.devices {
      #expect(try await device.outline() == ["Plan", "- since the backup", "- second", "- on the new device"])
      #expect(try await device.conflicts().isEmpty)
    }
    await world.end()
  }

  // Made once

  @Test func shouldMakeTheStarterOnceOnDevicesThatBeganOnTheirOwn() async throws {
    let world = try DeviceWorld(3)
    for device in world.devices {
      #expect(try await StarterContent.add(to: device.workspace) != nil)
      world.time.advance(by: 3600)
    }
    let outline = try await world[0].outline()
    try await world.connect()
    try await Self.expectAgreement(world)
    for device in world.devices {
      #expect(try await device.outline() == outline)
      #expect(try await StarterContent.add(to: device.workspace) == nil)
      #expect(try await device.conflicts().isEmpty)
      #expect(try await device.workspace.read { try $0.templates().count } == 1)
    }
    await world.end()
  }

  @Test func shouldMakeTheRecurringPageOfADayOnceWhereverItIsMadeFirst() async throws {
    let (world, page) = try await Self.shared(3)
    let template = try await world[0].templates.create(from: page, named: "Journal")
    try await world[0].templates.setRecurrence(RecurrenceRule(.daily, start: CivilDate(world[0].now, in: .gmt)), of: template.id)
    try await world[0].deleteForever(page)
    try await world.settle()
    // Three days on their own, on which each device makes its pages and one goes on with its own.
    for _ in 0..<3 {
      world.advance(days: 1)
      for device in world.devices {
        #expect(await device.upkeep.run()?.entries.contains { $0.step == .recurring } == true)
        world.time.advance(by: 600)
      }
    }
    let made = try await world[1].workspace.read { try $0.pages(in: .workspace).map(\.id) }
    #expect(made.count >= 3)
    try await world[1].setText("written in the journal", ofLine: 0, on: try #require(made.last))
    try await Self.expectAgreement(world)
    for device in world.devices {
      #expect(try await device.workspace.read { try $0.pages(in: .workspace).map(\.id) } == made)
      #expect(try await device.outline().filter { $0 == "- written in the journal" }.count == 1)
      #expect(try await device.conflicts().isEmpty)
    }
    await world.end()
  }

  // Away

  @Test func shouldTakeInAYearOfTheOthersAndKeepItsOwnDays() async throws {
    let (world, page) = try await Self.shared(3)
    try await world[2].setText("before leaving", ofLine: 0, on: page)
    let own = try await world[2].write("Travel", ["on the way"], in: .page(page))
    for month in 1...12 {
      world.advance(days: 30)
      for device in world.devices.prefix(2) {
        try await device.addLine("month \(month) of \(device.name)", to: page)
        let short = try await device.write("Short \(month)")
        try await device.deleteForever(short)
        await device.upkeep.run()
      }
      try await world.settle(Array(world.devices.prefix(2)))
    }
    try await world[1].deleteForever(page)
    try await world.settle(Array(world.devices.prefix(2)))
    try await world[2].setText("on returning", ofLine: 0, on: own)
    try await Self.expectAgreement(world)
    let outline = try await world[0].outline()
    #expect(outline.first == "Plan" && outline.contains("- before leaving") && outline.contains("  Travel") && outline.contains("  - on returning"))
    #expect(outline.count { $0.hasPrefix("- month") } == 24, "a page comes back whole")
    await world.end()
  }
}

extension SyncMoveOutcome {
  fileprivate var isMoved: Bool { if case .moved = self { true } else { false } }
}
