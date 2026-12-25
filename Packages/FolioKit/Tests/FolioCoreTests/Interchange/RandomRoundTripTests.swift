import Foundation
import ShadowCore
import ShadowTestSupport
import Testing

@testable import FolioCore

/// Whatever there is comes back, and is not lost beside what somebody added.
@Suite("Round trip of random workspaces", TestTimeLimit.property)
struct RandomRoundTripTests {
  private static let titles = [
    "Plan", "plan", "Séance", "Se\u{301}ance", "a/b\\c", "שלום עולם", "مرحبا", "👩‍👩‍👧 family", "CON", ".hidden", "~$x.md", "a  b", "Attachments", "%20", "#1 [x](y)", "",
  ]

  private static func grown(_ seed: UInt64) async throws -> TestDesk {
    var generator = SeededGenerator(seed: seed)
    let desk = try TestDesk(seed: seed + 1)
    _ = try await RandomWorkspace.grow(desk, using: &generator, steps: 50)
    for _ in 0..<4 { try await desk.addPage(generator.pick(from: titles)) }
    // Whoever writes them: a title is one line, a tag has a name, a page in a database is a row, and a database none.
    let all = try await desk.workspace.read { try $0.all(PageRecord.self) }
    let databases = Set(all.filter { $0.variant == .database }.map(\.id))
    for page in all {
      try await desk.change(page.id) {
        $0.title = PageTitle.oneLine($0.title)
        if let holder = $0.place.container.parent, databases.contains(holder) { $0.place.container = $0.variant == .database ? .workspace : .database(holder) }
      }
    }
    try await desk.workspace.write { _, transaction in
      for tag in try IndexReads(transaction).tags() where tag.name.allSatisfy(\.isWhitespace) { try TagRecord.edit(tag.id, in: &transaction) { $0.name = "Tag" } }
    }
    let pages = try await desk.workspace.read { try PageForest(in: $0).live }
    for page in pages {
      try await desk.edit(page.id) { tree in
        for id in tree.ordered { tree.update(id) { if $0.type != .image, $0.type != .file { $0.attributes.file = nil } } }
      }
    }
    for page in pages.suffix(14) {
      var trees = RandomTrees(SeededGenerator(seed: generator.next()), .html, blocks: 10)
      let branches = trees.branches().linked(to: pages.map(\.id), using: &generator).linkingOnly(to: Set(pages.map(\.id)))
      try await desk.edit(page.id) { $0.insert(branches, at: BlockPosition(index: 0)) }
      if generator.chance(0.3) {
        let title = generator.pick(from: titles)
        try await desk.change(page.id) { $0.title = title }
      }
    }
    return desk
  }

  /// Generated pictures are nowhere.
  private static func unexpected(_ content: ImportedContent) -> [String] { content.warnings.filter { !$0.hasPrefix("attachment_missing ") } }

  /// Random references say a wrong size, and an import takes that of the file.
  private static func compared(_ text: WorkspaceText) -> WorkspaceText {
    var text = text
    text.edit { $1.replacing(#/"bytes":\d+,/#, with: "") }
    return text
  }

  @Test(arguments: 0..<12) func shouldBringBackWhateverThereIs(seed: UInt64) async throws {
    let trip = try await Trip(try await Self.grown(seed))
    let (content, text) = try await trip.bring(seed % 2 == 0 ? .archive : .folder)
    #expect(Self.unexpected(content) == [])
    let wanted = try await WorkspaceText(trip.source, trip.export.sidecar().roots)
    expectNone(Self.compared(wanted).differences(to: Self.compared(text)))
  }

  /// A synced block comes back as a copy, and a database without the templates of its rows.
  @Test(arguments: 200..<208) func shouldBringBackWhatBelongsToThePages(seed: UInt64) async throws {
    let desk = try await Self.grown(seed)
    var generator = SeededGenerator(seed: seed)
    try await CarriedContentTests.addBelongings(to: desk, using: &generator)
    let trip = try await Trip(desk)
    let (content, text) = try await trip.bring()
    #expect(Self.unexpected(content) == [])
    let templates = try await desk.workspace.read { reads in try reads.templates() + DeletedTemplates.load(in: reads).templates.map(\.template) }
    for template in templates where template.variant == .block { try await desk.templates.deleteForever(template.id) }
    var wanted = try await WorkspaceText(desk, trip.export.sidecar().roots)
    wanted.edit { $1.replacing(#/"layout":\{"default_template":"[^"]*"\},/#, with: "") }
    expectNone(Self.compared(wanted).differences(to: Self.compared(text)))
  }

  /// The file of every page gets a line at its end, so that all that comes back is put together from the file and the record.
  @Test(arguments: 100..<112) func shouldKeepEverythingBesideNewWords(seed: UInt64) async throws {
    var trip = try await Trip(try await Self.grown(seed))
    for (path, data) in trip.files where path.hasSuffix(".md") { trip.files[path] = data + Data("\nAnd more.\n".utf8) }
    let (content, text) = try await trip.bring()
    #expect(Self.unexpected(content) == [])
    var wanted = try await WorkspaceText(trip.source, trip.export.sidecar().roots)
    let written = Set(try trip.export.sidecar().items.filter { $0.path != nil }.map(\.page.title))
    wanted.append(#"paragraph "And more.""#) { _, title in written.contains(title) }
    expectNone(Self.compared(wanted).differences(to: Self.compared(text)))
  }
}

extension [BlockBranch] {
  /// Without the links to pages that are nowhere.
  fileprivate func linkingOnly(to pages: Set<PageID>) -> [BlockBranch] {
    func known(_ text: RichText) -> RichText { text.mappingTargets { target in target.page.map(pages.contains) ?? true ? target : nil } }
    return map { branch in
      var block = branch.block
      block.text = known(block.text)
      if !block.attributes.caption.isEmpty { block.attributes.caption = known(block.attributes.caption) }
      if !block.attributes.cells.isEmpty { block.attributes.cells = block.attributes.cells.mapValues(known) }
      return BlockBranch(block, branch.children.linkingOnly(to: pages))
    }
  }
}
