import Foundation
import ShadowCore
import ShadowSyncRuntime
import Testing

@testable import FolioCore

/// One device deletes a page for good while another, not knowing, goes on with it.
@Suite("Deletions and edits on two devices", TestTimeLimit.standard)
struct DeviceDeletionTests {
  /// A page both devices have.
  private static func shared(_ count: Int = 2, _ lines: [String] = ["first", "second"], foldsSoon: Bool = false) async throws -> (world: DeviceWorld, page: PageID) {
    let world = try DeviceWorld(count, foldsSoon: foldsSoon)
    try await world.connect()
    let page = try await world[0].write("Plan", lines)
    try await world.settle()
    return (world, page)
  }

  private static func expect(_ outline: [String], in world: DeviceWorld, _ comment: Comment? = nil, sourceLocation: SourceLocation = #_sourceLocation) async throws {
    try await world.settle()
    for device in world.devices {
      let shown = try await device.outline()
      #expect(shown == outline, comment, sourceLocation: sourceLocation)
    }
    let faults = try await DeviceAgreement.faults(among: world.devices)
    #expect(faults.isEmpty, sourceLocation: sourceLocation)
    await world.end()
  }

  @Test(arguments: [true, false]) func shouldKeepWordsThatWereSentBeforeTheDeletionArrived(_ deletesFirst: Bool) async throws {
    let (world, page) = try await Self.shared()
    if deletesFirst { try await world[0].deleteForever(page) }
    world.time.advance(by: 60)
    try await world[1].setText("changed", ofLine: 0, on: page)
    world.time.advance(by: 60)
    if !deletesFirst { try await world[0].deleteForever(page) }
    try await world[1].sync()
    try await Self.expect(["Plan", "- changed", "- second"], in: world)
  }

  /// Once a device has replaced what it sent by a base, all that others hear of the deletion is in there.
  @Test func shouldKeepWordsWhenABaseTellsOfTheDeletion() async throws {
    let (world, page) = try await Self.shared(foldsSoon: true)
    try await world[1].setText("changed", ofLine: 0, on: page)
    try await world[1].sync()
    world.time.advance(by: 60)
    try await world[0].deleteForever(page)
    for _ in 0..<2 {
      try await world[0].sync()
      world.time.advance(by: 7200)
    }
    try await Self.expect(["Plan", "- changed", "- second"], in: world)
  }

  @Test(arguments: [true, false]) func shouldKeepALineThatWasAddedBeforeTheDeletionArrived(_ deletesFirst: Bool) async throws {
    let (world, page) = try await Self.shared()
    if deletesFirst { try await world[0].deleteForever(page) }
    world.time.advance(by: 60)
    try await world[1].addLine("added", to: page)
    world.time.advance(by: 60)
    if !deletesFirst { try await world[0].deleteForever(page) }
    try await world[1].sync()
    try await Self.expect(["Plan", "- first", "- second", "- added"], in: world)
  }

  @Test func shouldKeepAConflictOnAPageDeletedElsewhere() async throws {
    let (world, page) = try await Self.shared(3)
    try await world[0].setText("mine", ofLine: 0, on: page)
    world.time.advance(by: 1)
    try await world[1].setText("theirs", ofLine: 0, on: page)
    for device in [world[0], world[1], world[0]] { try await device.sync() }
    #expect(try await world[0].conflicts() == ["mine"])
    try await world[2].deleteForever(page)
    try await world.settle()
    for device in world.devices {
      let outline = try await device.outline()
      let conflicts = try await device.conflicts()
      #expect(outline.first == "Plan" && (outline + conflicts).contains { $0.contains("mine") } && outline.contains("- theirs"), "\(outline) \(conflicts)")
    }
    await world.end()
  }

  @Test func shouldLetGoOfAPageNobodyTouchedSince() async throws {
    let (world, page) = try await Self.shared()
    try await world[1].setText("seen", ofLine: 0, on: page)
    try await world.settle()
    try await world[0].setText("last words", ofLine: 0, on: page)
    try await world[0].deleteForever(page)
    try await Self.expect([], in: world)
  }

  @Test func shouldKeepInTheTrashWhatWasWrittenBeforeBothDevicesThrewItAway() async throws {
    let (world, page) = try await Self.shared()
    try await world[1].setText("changed", ofLine: 0, on: page)
    try await world[1].pages.trash([page])
    try await world[1].sync()
    try await world[0].deleteForever(page)
    try await world.settle()
    for device in world.devices {
      #expect(try await device.outline().isEmpty)
      #expect(try await device.trash() == ["Plan"])
      try await device.pages.restore(device.workspace.read { try TrashList.load(in: $0).items.map(\.id) })
    }
    try await Self.expect(["Plan", "- changed", "- second"], in: world)
  }

  @Test func shouldLetGoOfAPageBothDevicesThrewAwayUntouched() async throws {
    let (world, page) = try await Self.shared()
    try await world[1].pages.trash([page])
    try await world[0].deleteForever(page)
    try await world.settle()
    #expect(try await world[1].trash().isEmpty)
    try await Self.expect([], in: world)
  }

  @Test func shouldKeepAPageTakenBackWhereItsDeletionHadNotArrived() async throws {
    let (world, page) = try await Self.shared()
    _ = try await world[0].write("Inside", ["deeper"], in: .page(page))
    try await world[0].pages.trash([page])
    try await world.settle()
    world.advance(days: 1)
    try await world[1].pages.restore([page])
    try await world[1].sync()
    // Not yet told of it, the other device goes on with what it had.
    await world[0].runtime.background()
    try await world[0].pages.deleteForever([page])
    try await Self.expect(["Plan", "- first", "- second", "  Inside", "  - deeper"], in: world)
  }

  // Words that were not stored yet

  @Test(arguments: [true, false]) func shouldKeepWordsThatWereNotSavedWhenTheDeletionArrived(_ comesBackAnyway: Bool) async throws {
    let (world, page) = try await Self.shared()
    if comesBackAnyway { try await world[1].addLine("saved", to: page) }
    let saver = EditorSaver(world[1].workspace)
    let known = try #require(try await world[1].workspace.read { try $0.page(page) })
    var editor = try await saver.open(page)
    let first = TextPlace.text(editor.tree.ordered[0])
    editor.insertText("typed", replacing: 0..<5, in: first, at: world[1].now)
    try await world[0].deleteForever(page)
    try await world[0].sync()
    try await world[1].sync()
    let pending = editor.beginCommit()
    let commit = try #require(pending)
    let error = await #expect(throws: FolioError.self) { _ = try await saver.save(commit) }
    #expect(error?.reason == .absent)
    #expect(try await saver.rescue(editor, of: known) == PageRecovery.recovered(page))
    try await Self.expect(["Plan", "- typed", "- second"] + (comesBackAnyway ? ["- saved"] : []), in: world)
  }

  @Test func shouldLetGoOfUnsavedWordsOnAPageDeletedOnTheSameDevice() async throws {
    let (world, page) = try await Self.shared()
    let saver = EditorSaver(world[1].workspace)
    var editor = try await saver.open(page)
    editor.focusEnd()
    try await world[1].deleteForever(page)
    #expect(try await saver.rescue(editor, of: nil) == nil)
    try await Self.expect([], in: world)
  }

  // A page deleted for good once more after it came back

  @Test(arguments: [true, false]) func shouldKeepWordsOfAPageThatCameBackAndWasDeletedAgain(_ areSaved: Bool) async throws {
    let (world, page) = try await Self.shared(3)
    let saver = EditorSaver(world[2].workspace)
    var editor = try await saver.open(page)
    editor.insertText("late", replacing: 0..<5, in: .text(editor.tree.ordered[0]), at: world[2].now)
    let pending = editor.beginCommit()
    let commit = try #require(pending)
    if areSaved { editor.committed(try await saver.save(commit)) }
    try await world[1].setText("changed", ofLine: 1, on: page)
    try await world[0].deleteForever(page)
    for device in [0, 1, 1, 0] { try await world[device].sync() }
    try await world[0].deleteForever(PageRecovery.recovered(page))
    for device in [0, 1, 2] { try await world[device].sync() }
    let new = areSaved ? try await world[2].workspace.read { try $0.successor(of: page) } : try await saver.rescue(editor, of: nil)
    #expect(new == PageRecovery.recovered(PageRecovery.recovered(page)))
    try await Self.expect([areSaved ? "Plan" : "", "- late", "- second"], in: world)
  }

  /// What was made anew carries no time of its own, but the device that deletes the page did not know of it all the same.
  @Test func shouldKeepWhatOneDeviceBroughtBackWhenAnotherDeletesThePageAgain() async throws {
    let (world, page) = try await Self.shared(3)
    try await world[1].addLine("one", to: page)
    try await world[2].edit(page) { $0.insert([BlockBranch(Block(.paragraph, "two"))], at: BlockPosition(index: 1)) }
    try await world[0].deleteForever(page)
    for device in [0, 2, 1, 1, 0] { try await world[device].sync() }
    try await world[0].deleteForever(PageRecovery.recovered(page))
    for device in [0, 2] { try await world[device].sync() }
    try await Self.expect(["Plan", "- first", "- two", "- second", "- one"], in: world)
  }

  /// Both make the same line anew, and the device that deletes the page again has seen the words of only one of them.
  @Test(arguments: [["one", "two"], ["two", "one"]]) func shouldKeepWhatTheSecondDeviceSaysOfALineBothBroughtBack(_ texts: [String]) async throws {
    let (world, page) = try await Self.shared(3)
    for (device, text) in zip([world[1], world[2]], texts) { try await device.setText(text, ofLine: 0, on: page) }
    try await world[0].deleteForever(page)
    for device in [0, 2, 1, 1, 0] { try await world[device].sync() }
    try await world[0].deleteForever(PageRecovery.recovered(page))
    for device in [0, 2] { try await world[device].sync() }
    try await world.settle()
    for device in world.devices {
      let (outline, conflicts) = (try await device.outline(), try await device.conflicts())
      #expect(outline.contains("- \(texts[1])") || conflicts.contains(texts[1]), "\(outline) \(conflicts)")
    }
    #expect(try await DeviceAgreement.faults(among: world.devices).isEmpty)
    await world.end()
  }

  @Test func shouldLetGoOfUnsavedWordsOnAPageThatCameBackAndWasDeletedOnTheSameDevice() async throws {
    let (world, page) = try await Self.shared()
    let saver = EditorSaver(world[1].workspace)
    var editor = try await saver.open(page)
    editor.focusEnd()
    try await world[1].addLine("saved", to: page)
    try await world[0].deleteForever(page)
    for device in [0, 1] { try await world[device].sync() }
    try await world[1].deleteForever(PageRecovery.recovered(page))
    #expect(try await saver.rescue(editor, of: nil) == nil)
    try await Self.expect([], in: world)
  }

  // Several texts for one place

  /// Its own text for the line arrives together with the deletion, which takes the line away before anyone could see one text replace the other.
  @Test(arguments: [true, false]) func shouldKeepWordsThatTheDeletingDeviceHadWrittenOver(_ areSent: Bool) async throws {
    let (world, page) = try await Self.shared()
    try await world[0].setText("mine", ofLine: 0, on: page)
    if areSent { try await world[0].sync() }
    world.time.advance(by: 60)
    try await world[1].setText("theirs", ofLine: 0, on: page)
    try await world[1].deleteForever(page)
    try await world[1].sync()
    try await world.settle()
    for device in world.devices { #expect(try await device.conflicts() == ["mine"]) }
    try await Self.expect(["Plan", "- theirs", "- second"], in: world)
  }

  @Test func shouldLetGoOfAPageWhoseConflictItsOwnerSawBeforeDeletingIt() async throws {
    let (world, page) = try await Self.shared()
    try await world[0].setText("mine", ofLine: 0, on: page)
    try await world[0].sync()
    world.time.advance(by: 60)
    try await world[1].setText("theirs", ofLine: 0, on: page)
    try await world.settle()
    #expect(try await world[1].conflicts() == ["mine"])
    try await world[1].deleteForever(page)
    try await Self.expect([], in: world)
  }

  @Test func shouldKeepBothTextsTwoDevicesGaveALineOfADeletedPage() async throws {
    let (world, page) = try await Self.shared(3)
    try await world[0].deleteForever(page)
    for (device, text) in [(world[1], "one"), (world[2], "two")] {
      world.time.advance(by: 60)
      try await device.setText(text, ofLine: 0, on: page)
      try await device.sync()
    }
    try await world.settle()
    for device in world.devices {
      let (outline, conflicts) = (try await device.outline(), try await device.conflicts())
      #expect(outline.first == "Plan" && outline.last == "- second" && outline.count == 3)
      #expect(Set(outline.dropFirst().prefix(1) + conflicts.map { "- \($0)" }) == ["- one", "- two"], "\(outline) \(conflicts)")
    }
    #expect(try await DeviceAgreement.faults(among: world.devices).isEmpty)
    await world.end()
  }

  /// A device that comes back late makes the page anew from what it has, which may be older than what became of it since.
  @Test func shouldNotTakeTheNewPageBackWhereALateDeviceMakesItToo() async throws {
    let (world, page) = try await Self.shared(3)
    try await world[2].addLine("late", to: page)
    try await world[1].setText("changed", ofLine: 0, on: page)
    try await world[0].deleteForever(page)
    let others = Array(world.devices.prefix(2))
    try await world.settle(others)
    let copy = PageRecovery.recovered(page)
    try await world[0].setText("changed again", ofLine: 0, on: copy)
    try await world[0].pages.rename(copy, to: "New plan")
    try await world.settle(others)
    world.advance(days: 100)
    try await Self.expect(["New plan", "- changed again", "- second", "- late"], in: world)
  }

  @Test func shouldKeepALineThatMovedToAPageThatIsStillThere() async throws {
    let (world, page) = try await Self.shared()
    let other = try await world[0].write("Other", ["here"])
    try await world.settle()
    try await world[1].moveLine(0, from: page, to: other)
    try await world[0].deleteForever(page)
    try await Self.expect(["Other", "- here", "- first"], in: world)
  }

  // Versions

  @Test func shouldKeepTheVersionsOfAPageThatComesBack() async throws {
    let (world, page) = try await Self.shared()
    let version = try await world[1].versions.save(page, named: "Before")
    try await world[1].setText("changed", ofLine: 0, on: page)
    try await world[0].versions.save(page, named: "Its last")
    try await world[0].deleteForever(page)
    try await world.settle()
    let copy = PageRecovery.recovered(page)
    for device in world.devices {
      let versions = try await device.workspace.read { try VersionList.load(copy, in: $0).versions }
      #expect(versions.contains { $0.id == PageRecovery.recovered(version) && $0.name == "Before" })
      #expect(versions.count == 2)
      let changes = try await device.versions.changes(since: PageRecovery.recovered(version))
      #expect(changes.tree.blocks.count { $0.kind != .same } == 1, "only the line that was changed is another")
    }
    _ = try await world[0].versions.restore(PageRecovery.recovered(version))
    try await Self.expect(["Plan", "- first", "- second"], in: world)
  }

  // Databases and templates

  @Test func shouldKeepADatabaseForTheRowThatWasWrittenInIt() async throws {
    let world = try DeviceWorld()
    try await world.connect()
    let database = try await world[0].pages.createDatabase(DatabaseDraft(title: "Tasks"), in: .workspace).page
    let writes = world[0].databases
    let state = try await writes.addProperty(PropertyDraft("State", .select, options: [OptionDraft("Open"), OptionDraft("Done")]), to: database)
    let options = try await world[0].workspace.read { try $0.options(of: state).map(\.id) }
    let row = try await writes.addRow(to: database, title: "Call", cells: [state: .option(options[1])])
    _ = try await writes.addRow(to: database, title: "Never touched")
    try await world.settle()
    try await world[1].addLine("asked them", to: row)
    try await world[0].deleteForever(database)
    try await world.settle()
    let recovered = PageRecovery.recovered(state)
    for device in world.devices {
      let (rows, cells, names) = try await device.workspace.read { reads in
        let rows = try reads.pages(in: .database(PageRecovery.recovered(database)))
        return (rows.map(\.title), try reads.cells(of: PageRecovery.recovered(row)), try reads.options(of: recovered).map(\.name))
      }
      #expect(rows == ["Call"] && names == ["Open", "Done"])
      #expect(cells == [recovered: .option(PageRecovery.recovered(options[1]))])
    }
    #expect(try await DeviceAgreement.faults(among: world.devices).isEmpty)
    await world.end()
  }

  @Test func shouldKeepARowThatWasAddedToADatabaseDeletedElsewhere() async throws {
    let world = try DeviceWorld()
    try await world.connect()
    let database = try await world[0].pages.createDatabase(DatabaseDraft(title: "Tasks"), in: .workspace).page
    let amount = try await world[0].databases.addProperty(PropertyDraft("Amount", .number), to: database)
    try await world.settle()
    let row = try await world[1].databases.addRow(to: database, title: "New", cells: [amount: .number(12)])
    try await world[0].deleteForever(database)
    try await world.settle()
    for device in world.devices {
      #expect(try await device.workspace.read { try $0.page(row)?.place.container } == .database(PageRecovery.recovered(database)))
      #expect(try await device.workspace.read { try $0.cells(of: row) } == [PageRecovery.recovered(amount): .number(12)])
    }
    #expect(try await DeviceAgreement.faults(among: world.devices).isEmpty)
    await world.end()
  }

  /// Making a database anew gives the values of the rows that are still there to its new columns, which other devices must not take for a deletion of the rows.
  @Test func shouldNotWaitForTheDeletionOfARowWhoseValuesMoved() async throws {
    let world = try DeviceWorld()
    try await world.connect()
    let database = try await world[0].pages.createDatabase(DatabaseDraft(title: "Tasks"), in: .workspace).page
    let amount = try await world[0].databases.addProperty(PropertyDraft("Amount", .number), to: database)
    try await world.settle()
    let row = try await world[1].databases.addRow(to: database, title: "New", cells: [amount: .number(12)])
    try await world[1].sync()
    // The deletion reaches one device before it has the row, and the row's own trash the other.
    try await world[0].deleteForever(database)
    try await world[0].sync()
    try await world[1].pages.trash([row])
    try await Self.expectRowInTrash(row, in: world)
  }

  private static func expectRowInTrash(_ row: PageID, in world: DeviceWorld) async throws {
    try await world.settle()
    for device in world.devices { #expect(try await device.trash().contains("New")) }
    #expect(try await DeviceAgreement.faults(among: world.devices).isEmpty)
    await world.end()
  }

  @Test(arguments: [true, false]) func shouldKeepATemplateThatWasChangedOrTakenBack(_ isRestored: Bool) async throws {
    let (world, page) = try await Self.shared()
    let (template, root) = try await { ($0.id, $0.root) }(world[0].templates.create(from: page, named: "Weekly"))
    if isRestored { try await world[0].templates.delete(template) }
    try await world.settle()
    if isRestored { try await world[1].templates.restore(template) } else { try await world[1].addLine("added", to: root) }
    try await world[0].templates.deleteForever(template)
    try await world.settle()
    for device in world.devices {
      let templates = try await device.workspace.read { try $0.templates() }
      #expect(templates.map(\.name) == ["Weekly"])
      let content = try await device.workspace.read { reads in try templates.first.map { try reads.blocks(of: $0.root) } }
      let lines = content.map { tree in tree.ordered.compactMap { tree[$0]?.text.plain } }
      #expect(lines == ["first", "second"] + (isRestored ? [] : ["added"]))
    }
    #expect(try await DeviceAgreement.faults(among: world.devices).isEmpty)
    await world.end()
  }

  @Test func shouldKeepATemplateThatCameBackWhenItsDatabaseIsDeleted() async throws {
    let world = try DeviceWorld()
    try await world.connect()
    let database = try await world[0].pages.createDatabase(DatabaseDraft(title: "Tasks"), in: .workspace).page
    let template = try await world[0].templates.create(.page, named: "Call", for: database)
    try await world.settle()
    try await world[1].addLine("asked them", to: template.root)
    try await world[0].templates.deleteForever(template.id)
    for device in [0, 1] { try await world[device].sync() }
    try await world[0].deleteForever(database)
    try await world.settle()
    for device in world.devices {
      let (templates, databases) = try await device.workspace.read { (try $0.templates(), try $0.pages(in: .workspace).map(\.id)) }
      #expect(databases.count == 1 && templates.map(\.database) == databases)
      let content = try await device.workspace.read { reads in try templates.first.map { try reads.blocks(of: $0.root) } }
      #expect(content.map { tree in tree.ordered.contains { tree[$0]?.text.plain == "asked them" } } == true)
    }
    #expect(try await DeviceAgreement.faults(among: world.devices).isEmpty)
    await world.end()
  }

  // What is inside of what goes

  @Test func shouldKeepAPageThatWasPutIntoOneDeletedElsewhere() async throws {
    let (world, page) = try await Self.shared()
    let inner = try await world[1].write("Inside", ["deeper"], in: .page(page))
    try await world[0].deleteForever(page)
    try await world.settle()
    #expect(try await world[0].workspace.read { try $0.page(inner)?.place.container } == .workspace)
    try await Self.expect(["Inside", "- deeper"], in: world)
  }

  @Test func shouldLeaveInTheTrashWhatWasThrownAwayInsideAPageThatIsGone() async throws {
    let (world, page) = try await Self.shared()
    _ = try await world[1].write("Inside", ["deeper"], in: .page(page))
    try await world[1].pages.trash([page])
    try await world[0].deleteForever(page)
    try await world.settle()
    for device in world.devices {
      #expect(try await device.outline().isEmpty)
      #expect(try await device.trash() == ["Inside"])
    }
    #expect(try await DeviceAgreement.faults(among: world.devices).isEmpty)
    await world.end()
  }

  // Deletions that take a while

  @Test(arguments: [true, false]) func shouldKeepWordsSavedOnAPageThatIsHalfGone(_ goesOnUnsaved: Bool) async throws {
    let (world, page) = try await Self.shared(3)
    let saver = EditorSaver(world[1].workspace)
    var editor = try await saver.open(page)
    let lines = editor.tree.ordered
    func type(_ words: String, isSaved: Bool) async throws {
      for line in lines { editor.insertText(words, replacing: 0..<5, in: .text(line), at: world[1].now) }
      guard isSaved else { return }
      let pending = editor.beginCommit()
      let commit = try #require(pending)
      editor.committed(try await saver.save(commit))
    }
    try await world[0].deletePart(of: page, lines[...0])
    for device in [0, 1] { try await world[device].sync() }
    try await world[2].setText("elsewhere", ofLine: 0, on: page)
    try await world[2].sync()
    try await type("typed", isSaved: true)
    // The next words know nothing yet of the id under which the first line went on.
    try await type("again", isSaved: !goesOnUnsaved)
    if goesOnUnsaved { editor.rebase(onto: try await saver.reading(page)) }
    try await world[0].pages.deleteForever([page])
    for device in [0, 1] { try await world[device].sync() }
    if goesOnUnsaved { #expect(try await saver.rescue(editor, of: nil) == PageRecovery.recovered(page)) }
    try await world.settle()
    for device in world.devices {
      let (outline, conflicts) = (try await device.outline(), try await device.conflicts())
      #expect(outline == ["Plan", "- again", "- againd"] && conflicts == ["elsewhere"], "\(outline) \(conflicts)")
    }
    #expect(try await DeviceAgreement.faults(among: world.devices).isEmpty)
    await world.end()
  }

  /// What waits for the deletion of a page has nothing left to wait for once this device deletes it.
  @Test func shouldForgetWhatWaitedForAPageThatIsDeletedHereToo() async throws {
    let (world, page) = try await Self.shared()
    let lines = try await world[1].workspace.read { try $0.blocks(of: page).ordered }
    try await world[0].deletePart(of: page, lines[...0])
    for device in [0, 1] { try await world[device].sync() }
    #expect(try await world[1].workspace.read { reads in try reads.run { try LostRecordTable.waitingPages(in: $0) } } == [page])
    try await world[1].pages.deleteForever([page])
    try await Self.expect([], in: world)
  }

  /// Deleting a long page takes several writes, and others can hear of the first of them alone.
  @Test(arguments: [true, false]) func shouldKeepAPageWhoseDeletionArrivesInParts(_ isEdited: Bool) async throws {
    let world = try DeviceWorld()
    try await world.connect()
    let page = try await world[0].write("Long", (1...(PagePurge.recordsPerWrite + 20)).map { "line \($0)" })
    try await world.settle()
    if isEdited { try await world[1].setText("changed", ofLine: 0, on: page) }
    try await world[0].deletePart(of: page)
    try await world[0].sync()
    try await world[1].sync()
    #expect(try await world[1].trash() == ["Long"], "it is only half gone")
    // Stopped half way, the deletion is taken back by the other device, or goes on.
    if isEdited { try await world[0].pages.deleteForever([page]) } else { try await world[1].pages.restore([page]) }
    try await world.settle()
    for device in world.devices {
      let outline = try await device.outline()
      #expect(outline.count == PagePurge.recordsPerWrite + 21 && outline.contains("- changed") == isEdited, "\(outline.count)")
    }
    #expect(try await DeviceAgreement.faults(among: world.devices).isEmpty)
    await world.end()
  }
}
