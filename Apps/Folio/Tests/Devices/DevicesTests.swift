import FolioCore
import Foundation
import ShadowAppShell
import ShadowCore
import ShadowStore
import ShadowSync
import ShadowSyncRuntime
import Testing

@testable import Folio

/// Devices of one owner, each with the vault, the services and the sync runtime the app has.
@MainActor
private final class Devices {
  let worlds: [WorkspaceWorld]
  /// A page they all have, with the lines `first` and `second`.
  private(set) var page = PageID.new()

  private init(_ worlds: [WorkspaceWorld]) { self.worlds = worlds }

  static func make(_ names: [String] = ["mac"]) async throws -> Devices {
    let phone = try WorkspaceWorld()
    let devices = Devices([phone] + (try names.map { try WorkspaceWorld(beside: phone, named: $0) }))
    let blocks = ["first", "second"].map { BlockBranch(Block(.paragraph, RichText($0))) }
    for world in devices.worlds {
      let workspace = try await world.open()
      if world === phone { devices.page = try await PageWrites(workspace).createPage(PageDraft(title: "Plan", blocks: blocks)).page }
      try await world.attach()
    }
    try await devices.settle()
    return devices
  }

  subscript(_ number: Int) -> FolioServices { get throws { try #require(worlds[number].holder.services) } }

  /// Opens the page in a device's editor, as its screen does.
  func open(on number: Int) async throws -> PageEditorModel {
    let services = try self[number]
    let editor = services.editors.model(for: page)
    editor.record = try await services.workspace.read { [page] in try $0.page(page) }
    editor.start()
    try await LibraryBench.until { editor.phase == .ready }
    return editor
  }

  func sync(_ number: Int) async throws {
    let runtime = try #require(worlds[number].sync.runtime)
    await runtime.changeNotice()
  }

  /// Passes on every device until all show the same and none has anything to send.
  func settle() async throws {
    try await LibraryBench.until { [self] in
      for number in worlds.indices { try await sync(number) }
      let shown = try await contents()
      var unsent = 0
      for number in worlds.indices { unsent += try await self[number].workspace.store.pendingChanges(limit: 1).count }
      return unsent == 0 && shown.allSatisfy { $0 == shown[0] }
    }
  }

  /// What each device has outside of its trash: every page with its lines, and the texts kept beside them.
  func contents() async throws -> [[String]] {
    var all = [[String]]()
    for number in worlds.indices {
      all.append(
        try await self[number].workspace.read { reads in
          let tree = try SidebarTree.load(in: reads)
          let pages = try tree.lines(open: Set(try reads.pages(in: .workspace).map(\.id))).flatMap { line in
            let blocks = try reads.blocks(of: line.id)
            return [line.page.title] + blocks.ordered.map { "- \(blocks[$0]?.text.plain ?? "")" }
          }
          return pages + (try ConflictList.load(in: reads).items.map { "kept: \($0.kept.plain)" }.sorted())
        })
    }
    return all
  }

  func deleteForever(on number: Int) async throws {
    let services = try self[number]
    await services.editors.flush(page)
    let writes = PageWrites(services.workspace)
    try await writes.trash([page])
    try await writes.deleteForever([page])
  }

  func end() async { for world in worlds { await world.end() } }
}

extension PageEditorModel {
  fileprivate func write(_ words: String, onLine line: Int) {
    let id = rows[line].id
    type(RichText(words), at: .text(id), selection: words.count..<words.count, typed: false)
  }

  fileprivate var lines: [String] { rows.compactMap { block($0.id)?.block.text.plain } }
}

@MainActor
@Suite("Devices", TestTimeLimit.standard)
struct DevicesTests {
  @Test("should show in an open editor what another device writes, and keep both texts of one line")
  func shouldShareAnOpenPage() async throws {
    let devices = try await Devices.make(["mac", "pad"])
    let editors = [try await devices.open(on: 0), try await devices.open(on: 1), try await devices.open(on: 2)]
    editors[0].write("from the phone", onLine: 0)
    editors[1].write("from the Mac", onLine: 0)
    editors[2].write("from the iPad", onLine: 1)
    for (number, editor) in editors.enumerated() {
      await editor.flush()
      #expect(editor.saveState == .saved, "\(number)")
    }
    try await devices.settle()
    try await LibraryBench.until { try await devices.contents().allSatisfy { $0.contains { $0.hasPrefix("kept: ") } } }
    try await devices.settle()
    let shown = try await devices.contents()[0]
    #expect(shown.contains("- from the iPad"))
    #expect(Set(shown.map { $0.replacing("kept: ", with: "- ") }) == ["Plan", "- from the phone", "- from the Mac", "- from the iPad"])
    for editor in editors { try await LibraryBench.until { editor.lines == shown[1...2].map { String($0.dropFirst(2)) } } }
    await devices.end()
  }

  @Test("should keep words that were still in the editor when another device deleted the page for good", arguments: [true, false])
  func shouldKeepUnsavedWords(_ isTyping: Bool) async throws {
    let devices = try await Devices.make()
    let editor = try await devices.open(on: 1)
    try await devices.deleteForever(on: 0)
    try await devices.sync(0)
    if isTyping { editor.write("not saved", onLine: 0) }
    try await devices.sync(1)
    try await LibraryBench.until { editor.phase == .gone && !editor.editor.isDirty }
    #expect(editor.saveState == .saved)
    try await devices.settle()
    #expect(try await devices.contents() == [[String]](repeating: isTyping ? ["Plan", "- not saved", "- second"] : [], count: 2))
    let page = devices.page
    #expect(try await devices[1].workspace.read { try $0.successor(of: page) != nil } == isTyping)
    await devices.end()
  }

  @Test("should take a window from a page deleted elsewhere to the one made anew")
  func shouldFollowAPageMadeAnew() async throws {
    let devices = try await Devices.make()
    let editor = try await devices.open(on: 1)
    let services = try devices[1]
    let window = FolioWindowModel()
    window.navigator.layout = .columns
    window.navigator.open(.page(devices.page))
    editor.write("sent before", onLine: 0)
    await editor.flush()
    try await devices.deleteForever(on: 0)
    let model = PageModel(page: devices.page, services: services, window: window)
    let going = Task { await model.goOnWithSuccessor() }
    try await devices.settle()
    await going.value
    let page = devices.page
    let found = try await services.workspace.read { try $0.successor(of: page) }
    #expect(found != nil && window.navigator.place == found.map { .page($0) })
    #expect(try await devices.contents()[0] == ["Plan", "- sent before", "- second"])
    await devices.end()
  }

  @Test("should go on together after sync was turned off and on again in the app")
  func shouldTurnSyncOffAndOn() async throws {
    let devices = try await Devices.make()
    let runtime = try #require(devices.worlds[1].sync.runtime)
    try await runtime.detach()
    let editor = try await devices.open(on: 1)
    editor.write("while off", onLine: 1)
    await editor.flush()
    let other = try await devices.open(on: 0)
    other.write("meanwhile", onLine: 0)
    await other.flush()
    try await devices.sync(0)
    #expect(editor.lines == ["first", "while off"])
    try await devices.worlds[1].attach()
    try await devices.settle()
    for editor in [editor, other] { try await LibraryBench.until { editor.lines == ["meanwhile", "while off"] } }
    await devices.end()
  }

  @Test("should have the starter and a day's recurring page once, though each device made them on its own")
  func shouldMakeEachThingOnce() async throws {
    let phone = try WorkspaceWorld()
    let worlds = [phone, try WorkspaceWorld(beside: phone)]
    func everywhere(_ body: (WorkspaceWorld, FolioWorkspace) async throws -> Void) async throws {
      for world in worlds { try await body(world, try await world.open()) }
    }
    try await everywhere { _, workspace in _ = try await StarterContent.add(to: workspace) }
    let workspace = try await phone.open()
    let template = try await TemplateWrites(workspace).create(.page, named: "Daily")
    try await TemplateWrites(workspace).setRecurrence(RecurrenceRule(.daily, start: workspace.moment().today), of: template.id)
    for world in worlds { try await world.attach() }
    try await everywhere { world, _ in try await world.sync.runtime?.detach() }

    let starters = try await workspace.read { try $0.pages(in: .workspace).map(\.id) }
    var made = [[PageID]]()
    try await everywhere { world, workspace in
      let upkeep = try #require(world.holder.services?.upkeep)
      upkeep.beginSteps()
      try await LibraryBench.until { upkeep.status.lastRun != nil && !upkeep.status.isRunning }
      made.append(try await workspace.read { try $0.pages(in: .workspace).map(\.id) })
    }
    #expect(!starters.isEmpty && made[0].count == starters.count + 1 && made[1] == made[0])

    for world in worlds { try await world.attach() }
    for world in worlds + worlds { await world.sync.runtime?.changeNotice() }
    try await everywhere { _, workspace in
      #expect(try await workspace.read { try $0.pages(in: .workspace).map(\.id) } == made[0])
      #expect(try await workspace.read { try ConflictList.load(in: $0).items.isEmpty })
      let health = try await WorkspaceHealth(workspace).check()
      #expect(health.orphanedPages + health.orphanedBlocks + health.loops == 0)
    }
    for world in worlds { await world.end() }
  }
}
