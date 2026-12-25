import Foundation
import ShadowCore
import ShadowSyncRuntime
import ShadowTestSupport
import Synchronization

@testable import FolioCore

/// The owner at one device, who does anything the app lets them do and whatever comes to mind. Every character written into a page is one of its own, so that it can
/// be told where it went.
struct DeviceOwner {
  let device: FolioDevice
  /// What the owner took away knowing it was there. Everything else in `written` has to stay.
  private(set) var forgotten = Set<Character>()
  /// The copies that went with that. The last one of a character can go although each owner still had another when they threw one away.
  private(set) var forgottenCopies = Set<KeptText.Copy>()
  /// What reached this device's store.
  private(set) var written = Set<Character>()
  private(set) var log = [String]()
  /// Errors that no action of an owner may meet.
  private(set) var faults = [String]()
  private var writer: RandomOwner
  private var editor: EditorState?
  private var patches = [RowPatch]()
  private var kept = KeptText()
  /// What was here when an upkeep had caught up with the storage and went on to empty the trash.
  private var caughtUp: KeptText.Words?

  /// Whether the owner mostly throws away and takes back, rather than writes.
  private let isCareless: Bool

  init(_ device: FolioDevice, first: UInt32, isCareless: Bool = false) {
    self.device = device
    self.isCareless = isCareless
    writer = RandomOwner(first: first)
  }

  private var workspace: FolioWorkspace { device.workspace }

  /// Does one thing. What the app refuses is part of an owner's life; anything else that goes wrong is a fault.
  mutating func act(_ random: inout SeededGenerator) async { await act((isCareless ? Self.carelessSteps : Self.steps).randomElement(using: &random) ?? .edit, &random) }

  private mutating func act(_ step: Step, _ random: inout SeededGenerator) async {
    await attempt("\(step)") { owner in
      if step != .edit, step != .rebase { try await owner.save() }
      owner.caughtUp = nil
      let held = step == .edit || step == .rebase ? KeptText.Words() : try await owner.held()
      let note = try await owner.perform(step, &random)
      guard step != .edit, step != .rebase else { return note }
      let (before, after) = (owner.caughtUp ?? held, try await owner.held())
      owner.written.formUnion(after.all)
      let lost = before.all.subtracting(after.all)
      if step.takesAway {
        // What is deleted wherever it shows is meant to go, and no version has to outlive that.
        owner.forgotten.formUnion(lost.union(before.shown.subtracting(after.shown)))
        owner.forgottenCopies.formUnion(before.copies.subtracting(after.copies))
      } else if !lost.isEmpty {
        owner.faults.append("\(step) lost \(lost.count) characters: \(note)")
      }
      return note
    }
  }

  /// Makes a few things of every sort for the devices to share.
  mutating func settleIn(_ random: inout SeededGenerator) async {
    for step in [Step.page, .page, .database, .folder, .row, .row, .link, .tag, .tag, .page, .template, .recurrence, .attach, .version] {
      await act(step, &random)
    }
  }

  /// Saves what is being edited and shows the page as the store has it now, as the app does once a sync has changed it.
  mutating func finish() async {
    await attempt("finish") { owner in
      try await owner.save()
      owner.editor = nil
      return ""
    }
  }

  mutating func refresh(_ random: inout SeededGenerator) async {
    guard editor != nil, Int.random(in: 0..<10, using: &random) < 8 else { return }
    await attempt("refresh") { owner in
      try await owner.rebase()
      return ""
    }
  }

  mutating func sync() async {
    await attempt("sync") { owner in
      try await owner.device.sync()
      return "\(owner.device.runtime.status)"
    }
  }

  mutating func takeLog() -> [String] {
    defer { log = [] }
    return log
  }

  private mutating func held() async throws -> KeptText.Words { try await kept.load(from: device) }

  private mutating func attempt(_ name: String, _ body: (inout DeviceOwner) async throws -> String) async {
    var note: String
    do {
      note = try await body(&self)
    } catch {
      note = "refused: \(error)"
      if Self.isFault(error) { faults.append("\(name): \(error)") }
    }
    log.append("\(device.name) \(name) \(note)")
  }

  private static func isFault(_ error: any Error) -> Bool {
    guard let error = error as? FolioError else { return true }
    return [.store, .invalidRecord, .blob].contains(error.reason)
  }

  // Editing

  private mutating func save() async throws {
    guard var editor, let commit = editor.beginCommit() else { return }
    let before = try await held().all
    do throws(FolioError) {
      editor.committed(try await EditorSaver(workspace).save(commit))
    } catch {
      guard error.reason == .absent else { throw error }
      self.editor = nil
      let words = RandomOwner.words(editor.tree.ordered, in: editor.tree)
      guard try await EditorSaver(workspace).rescue(editor, of: nil) != nil else { return }
      let after = try await held().all
      written.formUnion(after)
      if !words.isSubset(of: after) { faults.append("\(words.subtracting(after).count) characters that were not saved on \(editor.page) are lost") }
      return
    }
    self.editor = editor
    let after = try await held().all
    written.formUnion(after)
    let lost = before.subtracting(after).subtracting(forgotten)
    if !lost.isEmpty { faults.append("saving \(editor.page) lost \(lost.count) characters") }
  }

  private mutating func rebase() async throws {
    guard let editor else { return }
    do {
      let stored = try await EditorSaver(workspace).reading(editor.page)
      self.editor?.rebase(onto: stored)
    } catch {
      guard FolioError.wrapping(error).reason == .absent else { throw error }
      try await save()
      self.editor = nil
    }
  }

  private mutating func edit(_ random: inout SeededGenerator) async throws -> String {
    if editor == nil || Int.random(in: 0..<12, using: &random) == 0 {
      try await save()
      editor = nil
      guard let page = try await popular(where: { !$0.isLocked }, &random) else { return "nothing to edit" }
      editor = try await EditorSaver(workspace).open(page)
      try await device.versions.snapshotIfNeeded(page)
    }
    guard var editor else { return "" }
    let before = RandomOwner.words(editor.tree.ordered, in: editor.tree)
    for _ in 0..<Int.random(in: 1...3, using: &random) { writer.act(on: &editor, &random, at: device.now) }
    forgotten.formUnion(before.subtracting(RandomOwner.words(editor.tree.ordered, in: editor.tree)))
    self.editor = editor
    if Int.random(in: 0..<3, using: &random) > 0 { try await save() }
    return "\(editor.page) \(writer.last)"
  }

  // Everything else

  enum Step: CaseIterable {
    case edit, rebase, page, folder, database, row, move, moveBlocks, trash, restore, delete, throwAway, empty, look, tag, retag, property, option, cell, link, view, undo
    case template, recurrence, removeTemplate, useTemplate, attach, version, dropVersion, useVersion, settle, favorite, duplicate, settings, upkeep

    /// Whether an owner knows that it takes words away.
    var takesAway: Bool {
      switch self {
      case .delete, .throwAway, .empty, .dropVersion, .settle, .upkeep, .removeTemplate: true
      default: false
      }
    }
  }

  private static let steps: [Step] =
    Array(repeating: .edit, count: 30) + Array(repeating: .move, count: 6) + Array(repeating: .page, count: 4) + Array(repeating: .trash, count: 3)
    + Array(repeating: .restore, count: 3) + Array(repeating: .cell, count: 5) + Array(repeating: .upkeep, count: 2) + Step.allCases

  private static let carelessSteps: [Step] =
    Array(repeating: .edit, count: 40) + Array(repeating: .page, count: 8) + Array(repeating: .trash, count: 12) + Array(repeating: .restore, count: 8)
    + Array(repeating: .delete, count: 10) + Array(repeating: .throwAway, count: 10) + Array(repeating: .empty, count: 5) + Array(repeating: .moveBlocks, count: 3)
    + Array(repeating: .settle, count: 3) + Array(repeating: .move, count: 6)
    + [.version, .version, .duplicate, .template, .template, .removeTemplate, .removeTemplate, .removeTemplate, .upkeep, .database, .row, .cell]

  private func records() async throws -> [PageRecord] { try await workspace.read { try $0.all(PageRecord.self) }.sorted { $0.id < $1.id } }

  /// Mostly the same few pages, so that the devices get in each other's way.
  private func popular(where isMeant: (PageRecord) -> Bool, _ random: inout SeededGenerator) async throws -> PageID? {
    let pages = try await records().filter { $0.variant == .page && $0.trashedAt == nil && isMeant($0) }.sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
    return (Int.random(in: 0..<3, using: &random) > 0 ? pages.prefix(2) : pages[...]).randomElement(using: &random)?.id
  }

  private func container(_ random: inout SeededGenerator) async throws -> PageContainer {
    let pages = try await records().filter { !$0.place.container.isTemplate }
    guard Int.random(in: 0..<3, using: &random) > 0, let page = pages.randomElement(using: &random) else { return .workspace }
    return page.variant == .database ? .database(page.id) : .page(page.id)
  }

  private func position(in container: PageContainer, _ random: inout SeededGenerator) async throws -> PagePosition {
    let siblings = try await workspace.read { try $0.pages(in: container).map(\.id) }
    let sibling = siblings.randomElement(using: &random)
    switch Int.random(in: 0..<4, using: &random) {
    case 0: return .first
    case 1: return sibling.map { .before($0) } ?? .last
    case 2: return sibling.map { .after($0) } ?? .last
    default: return .last
    }
  }

  private mutating func perform(_ step: Step, _ random: inout SeededGenerator) async throws -> String {
    let pages = try await records()
    let page = pages.randomElement(using: &random)
    let live = pages.filter { $0.trashedAt == nil && !$0.place.container.isTemplate }.randomElement(using: &random)
    let trashed = pages.filter { $0.trashedAt != nil }.randomElement(using: &random)
    let number = Int.random(in: 0..<1000, using: &random)
    switch step {
    case .edit: return try await edit(&random)
    case .rebase: try await rebase()
    case .page:
      let container = try await container(&random)
      let blocks = writer.page(&random, blocks: 0...4).branches
      let position = try await position(in: container, &random)
      let link = number.isMultiple(of: 3) ? BlockPosition(index: 0) : nil
      return "\(try await device.pages.createPage(PageDraft(title: "Page \(number)", blocks: blocks), in: container, at: position, linkedAt: link).page) in \(container)"
    case .folder: return "\(try await device.pages.createFolder(titled: "Folder \(number)", in: number.isMultiple(of: 2) ? .workspace : container(&random)))"
    case .database: return "\(try await device.pages.createDatabase(DatabaseDraft(title: "Database \(number)", starter: .init()), in: container(&random)).page)"
    case .row: return try await row(number, &random)
    case .move:
      let moved = pages.filter { !$0.place.container.isTemplate && $0.trashedAt == nil }.shuffled(using: &random).prefix(number % 2 + 1).map(\.id)
      let container = try await container(&random)
      try await device.pages.move(moved, to: container, at: position(in: container, &random))
      return "\(moved) to \(container)"
    case .moveBlocks: return try await moveBlocks(&random)
    case .trash:
      guard let live else { return "" }
      return "\(try await device.pages.trash([live.id]))"
    case .restore:
      guard let trashed else { return "" }
      return "\(try await device.pages.restore([trashed.id]))"
    case .delete:
      guard let trashed else { return "" }
      return "\(trashed.id) \(try await device.pages.deleteForever([trashed.id]))"
    case .throwAway:
      if number.isMultiple(of: 5), let template = try await workspace.read({ try $0.templates() }).randomElement(using: &random) {
        try await device.templates.deleteForever(template.id)
        return "\(template.id)"
      }
      guard let page = try await popular(where: { !$0.place.container.isTemplate }, &random) else { return "" }
      try await device.deleteForever(page)
      return "\(page)"
    case .empty:
      guard number.isMultiple(of: 3) else { return "" }
      return "\(try await device.pages.emptyTrash())"
    case .look: return try await look(live, number)
    case .tag: return "\(try await device.tags.create("Tag \(number % 6)"))"
    case .retag: return try await retag(live, number, &random)
    case .property, .option, .cell, .link, .view, .undo: return try await database(step, number, &random)
    case .template, .recurrence, .removeTemplate, .useTemplate: return try await template(step, page: live, number, &random)
    case .attach: return try await attach(to: live, number)
    case .version:
      guard let page else { return "" }
      if number.isMultiple(of: 2) { return "\(try await device.versions.save(page.id, named: "Version \(number)"))" }
      return "\(String(describing: try await device.versions.snapshotIfNeeded(page.id)))"
    case .dropVersion, .useVersion:
      guard let version = try await workspace.read({ try $0.all(VersionRecord.self) }).randomElement(using: &random) else { return "" }
      if step == .dropVersion { try await device.versions.delete([version.id]) } else { _ = try await device.versions.restore(version.id) }
      return "\(version.id) of \(version.page)"
    case .settle:
      let conflicts = try await workspace.read { try $0.all(ConflictRecord.self).map(\.id) }.sorted()
      guard let conflict = conflicts.randomElement(using: &random), let choice = ConflictChoice.allCases.randomElement(using: &random) else { return "" }
      return "\(conflict) \(choice) \(try await ConflictWrites(workspace).resolve([conflict], choice))"
    case .favorite:
      guard let live else { return "" }
      if live.favorite == nil { try await device.pages.addFavorites([live.id]) } else { try await device.pages.removeFavorites([live.id]) }
      return "\(live.id)"
    case .duplicate:
      guard let live else { return "" }
      return "\(live.id) as \(try await device.pages.duplicate(live.id, suffix: "copy"))"
    case .settings: try await WorkspaceSettings(workspace).update { $0.name = "Workspace \(number)" }
    case .upkeep: return try await upkeep()
    }
    return ""
  }

  private mutating func upkeep() async throws -> String {
    let seen = Mutex<KeptText.Words?>(nil)
    let steps = WorkspaceUpkeep(workspace, language: .english) { [device] in
      let clock = await device.expiry()
      var text = KeptText()
      let words = try? await text.load(from: device)
      seen.withLock { $0 = words }
      return clock
    }
    let entries = await steps.run()?.entries ?? []
    // As the app does, which follows what a sync notes. A text noted by the sync that went before the trash was emptied can have gone with its page.
    try await device.keep()
    caughtUp = seen.withLock { $0 }
    return "\(entries.map { "\($0.step.rawValue) \($0.outcome)" })"
  }

  private mutating func moveBlocks(_ random: inout SeededGenerator) async throws -> String {
    let pages = try await records().filter { $0.variant == .page && !$0.isLocked && $0.trashedAt == nil }.shuffled(using: &random)
    guard pages.count > 1 else { return "" }
    let saver = EditorSaver(workspace)
    var (from, to) = (try await saver.open(pages[0].id), try await saver.open(pages[1].id))
    guard let block = from.tree.roots.randomElement(using: &random), let branch = from.tree.branch(of: block), to.paste([branch]) != nil else { return "" }
    guard let put = to.beginCommit() else { return "" }
    _ = try await saver.save(put)
    from.delete([block])
    if let taken = from.beginCommit() { _ = try await saver.save(taken) }
    return "\(block) from \(pages[0].id) to \(pages[1].id)"
  }

  private func look(_ page: PageRecord?, _ number: Int) async throws -> String {
    guard let page else { return "" }
    switch number % 8 {
    case 0: try await device.pages.rename(page.id, to: "Renamed \(number)")
    case 1: try await device.pages.setIcon(.emoji("\u{1F331}"), of: page.id)
    case 2: try await device.pages.setIcon(.symbol("leaf", .green), of: page.id)
    case 3: try await device.pages.setIcon(nil, of: page.id)
    case 4: try await device.pages.setCover(.color(.blue), of: page.id)
    case 5: try await device.pages.setSummary("Summary \(number)", of: page.id)
    case 6: try await device.pages.setLocked(!page.isLocked, page.id)
    default: try await device.pages.setLayout(of: page.id) { $0.isFullWidth.toggle() }
    }
    return "\(number % 8) of \(page.id)"
  }

  private func retag(_ page: PageRecord?, _ number: Int, _ random: inout SeededGenerator) async throws -> String {
    let tags = try await workspace.read { try $0.tags().map(\.id) }.sorted()
    guard let tag = tags.randomElement(using: &random), let other = tags.randomElement(using: &random), let page else { return "" }
    switch number % 8 {
    case 0: try await device.tags.rename(tag, to: "Tag \(number % 7)")
    case 1: try await device.tags.setColor(.red, of: tag)
    case 2: try await device.tags.merge(tag, into: other)
    case 3: try await device.tags.delete(tag)
    case 4: try await device.tags.remove(tag, from: [page.id])
    case 5: try await device.tags.setTags([tag, other], of: page.id)
    default: try await device.tags.add(tag, to: [page.id])
    }
    return "\(number % 8) \(tag) \(other) \(page.id)"
  }

  private func row(_ number: Int, _ random: inout SeededGenerator) async throws -> String {
    guard let database = try await records().filter({ $0.variant == .database }).randomElement(using: &random) else { return "" }
    let rows = try await workspace.read { try $0.pages(in: .database(database.id)).map(\.id) }
    guard let row = rows.randomElement(using: &random), number % 4 > 1 else {
      return "\(try await device.databases.addRow(to: database.id, title: "Row \(number)")) in \(database.id)"
    }
    if number % 4 == 2 { try await device.databases.moveRows([row], to: .first, in: database.id) } else { try await device.databases.trashRows([row]) }
    return "\(number % 4) \(row)"
  }

  private mutating func database(_ step: Step, _ number: Int, _ random: inout SeededGenerator) async throws -> String {
    if step == .undo {
      guard let patch = patches.randomElement(using: &random) else { return "" }
      patches.append(try await device.databases.undo(patch))
      return ""
    }
    let databases = try await records().filter { $0.variant == .database }
    guard let database = databases.randomElement(using: &random)?.id, let other = databases.randomElement(using: &random)?.id else { return "" }
    let (properties, rows, views) = try await workspace.read { reads in
      (try reads.properties(of: database), try reads.pages(in: .database(database)).map(\.id), try reads.views(of: database))
    }
    let writes = device.databases
    guard let property = properties.randomElement(using: &random) else {
      return "\(try await writes.addProperty(PropertyDraft("Notes", .text), to: database))"
    }
    let option = try await workspace.read { try $0.options(of: property.id) }.randomElement(using: &random)?.id
    let row = rows.randomElement(using: &random)
    let types: [PropertyType] = [.text, .number, .select, .multiSelect, .status, .date, .checkbox, .url, .files]
    switch step {
    case .property:
      switch number % 7 {
      case 0: try await writes.renameProperty(property.id, to: "Property \(number % 9)")
      case 1: try await writes.changeType(of: property.id, to: types[number % types.count], makingOptions: number.isMultiple(of: 2))
      case 2: try await writes.moveProperty(property.id, to: .first)
      case 3: try await writes.deleteProperty(property.id, withOtherSide: number.isMultiple(of: 2))
      case 4: try await writes.duplicateProperty(property.id)
      default: try await writes.addProperty(PropertyDraft("Property \(number % 9)", types[number % types.count]), to: database)
      }
    case .option:
      guard let option else {
        try await writes.addOption(OptionDraft("Option \(number % 4)"), to: property.id)
        break
      }
      switch number % 4 {
      case 0: try await writes.renameOption(option, to: "Option \(number % 9)")
      case 1: try await writes.deleteOption(option)
      case 2: try await writes.recolorOption(option, .red)
      default: try await writes.addOption(OptionDraft("Option \(number % 9)"), to: property.id)
      }
    case .cell:
      guard let row else { return "no row" }
      if property.type == .files {
        let file = try await workspace.addFile(Data("file \(device.name) \(number)".utf8), name: "\(number).txt", type: "public.plain-text")
        patches.append(try await writes.editFiles(of: property.id, in: [row]) { $0 + [file] })
      } else if let option {
        patches.append(try await writes.toggleOption(option, of: property.id, in: [row]))
      } else {
        let texts = ["12", "2026-03-10", "yes", "", "word \(number)", "https://example.com"]
        patches.append(try await writes.setText(texts[number % texts.count], of: .property(property.id), in: [row], locale: Locale(identifier: "en_US")))
      }
    case .link:
      guard property.type == .relation, let row else {
        if number.isMultiple(of: 2) {
          return "\(try await writes.addTwoWayRelation("Link \(number % 5)", in: database, to: other, otherName: "Back \(number % 5)"))"
        }
        var draft = PropertyDraft("Link", .relation)
        draft.config.relatedDatabase = other
        return "\(try await writes.addProperty(draft, to: database))"
      }
      let related = property.config.relatedDatabase ?? database
      guard let target = try await workspace.read({ try $0.pages(in: .database(related)).map(\.id) }).randomElement(using: &random) else { return "" }
      patches.append(try await writes.toggleLink(to: target, of: property.id, in: row))
    default:
      guard let view = views.randomElement(using: &random) else { return "\(try await writes.addView("View \(number)", .board, to: database))" }
      switch number % 5 {
      case 0: try await writes.setSorts([SortRule(.property(property.id))], of: view.id)
      case 1: try await writes.setGrouping(GroupingRule(.property(property.id)), of: view.id)
      case 2: try await writes.deleteView(view.id)
      case 3: try await writes.setColumns([.property(property.id)], visible: number.isMultiple(of: 2), of: view.id)
      default: try await writes.addView("View \(number)", .table, to: database)
      }
    }
    return "\(number) \(property.id) in \(database)"
  }

  private func template(_ step: Step, page: PageRecord?, _ number: Int, _ random: inout SeededGenerator) async throws -> String {
    let templates = try await workspace.read { try $0.templates() }.sorted { $0.id < $1.id }
    guard step != .template, let template = templates.randomElement(using: &random) else {
      guard let page, page.variant != .folder else { return "" }
      return "\(try await device.templates.create(from: page.id, named: "Template \(number)", including: [.subpages, .rows]).id) from \(page.id)"
    }
    switch step {
    case .recurrence:
      let start = CivilDate(device.now, in: .gmt)
      try await device.templates.setRecurrence(number.isMultiple(of: 4) ? nil : RecurrenceRule(.daily, every: number % 3 + 1, start: start), of: template.id)
      if let page, number.isMultiple(of: 3) { try await device.templates.setDestination(page.id, of: template.id) }
    case .removeTemplate:
      let deleted = try await workspace.read { try DeletedTemplates.load(in: $0) }.templates.randomElement(using: &random)
      guard let deleted, number % 3 > 0 else {
        try await device.templates.delete(template.id)
        break
      }
      if number % 3 == 1 { try await device.templates.restore(deleted.id) } else { try await device.templates.deleteForever(deleted.id) }
      return "\(number % 3) \(deleted.id)"
    default:
      let runner = TemplateRunner(workspace, language: .english)
      guard let page, page.variant == .page, !page.isLocked, number.isMultiple(of: 2) else {
        return "\(template.id) made \(try await runner.create(template.id, in: container(&random)))"
      }
      try await runner.insert(template.id, into: page.id)
    }
    return "\(number) \(template.id) \(String(describing: page?.id))"
  }

  private func attach(to page: PageRecord?, _ number: Int) async throws -> String {
    guard let page else { return "" }
    let file = try await workspace.addFile(Data("picture \(device.name) \(number)".utf8), name: "\(number).png", type: "public.png", size: (3, 2))
    switch number % 3 {
    case 0: try await device.pages.setIcon(.image(file.blob), of: page.id)
    case 1: try await device.pages.setCover(.image(file, offset: 500), of: page.id)
    default:
      guard page.variant == .page, !page.isLocked else { return "" }
      var attributes = BlockAttributes()
      attributes.file = file
      var editor = try await EditorSaver(workspace).open(page.id)
      editor.insert([BlockBranch(Block(.image, attributes: attributes))], at: BlockPosition(index: 0))
      if let commit = editor.beginCommit() { _ = try await EditorSaver(workspace).save(commit) }
    }
    return "\(file.blob) to \(page.id)"
  }
}
