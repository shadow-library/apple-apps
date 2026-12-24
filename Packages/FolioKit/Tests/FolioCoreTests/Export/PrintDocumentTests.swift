import Foundation
import ShadowCore
import ShadowSync
import Testing

@testable import FolioCore

@Suite("PrintDocument", TestTimeLimit.standard)
struct PrintDocumentTests {
  /// What a renderer could not draw: links that lead nowhere, numbers used twice, tables whose rows do not fit.
  static func problems(in document: PrintDocument) -> [String] {
    var problems = [String]()
    var ids = [Int]()
    var places = [PrintPlace]()
    var links = [PrintPlace]()
    var pictures = Set<BlobID>()
    func look(at text: PrintText) { for span in text.spans { if case .place(let place) = span.link { links.append(place) } } }
    func look(at link: PrintLink?) { if case .place(let place) = link { links.append(place) } }
    func look(at icon: PageIcon?) { if case .image(let blob) = icon { pictures.insert(blob) } }
    func look(at blocks: [PrintBlock]) {
      if blocks.last?.keepsWithNext ?? false { problems.append("the last block waits for another") }
      for block in blocks {
        ids.append(block.id)
        if let anchor = block.anchor { places.append(.block(anchor)) }
        switch block.content {
        case .paragraph(let text), .heading(let text, _), .item(let text, _), .file(_, let text), .bookmark(_, _, _, let text), .code(_, _, let text): look(at: text)
        case .quote(let text, let blocks):
          look(at: text)
          look(at: blocks)
        case .callout(let text, let icon, _, let blocks):
          look(at: text)
          look(at: icon)
          look(at: blocks)
        case .divider: break
        case .picture(let file, _, _, let text, let link):
          pictures.insert(file.blob)
          look(at: text)
          look(at: link)
        case .pageLink(_, let icon, let link):
          look(at: icon)
          look(at: link)
        case .table(let table):
          for row in table.rows + [table.header].compactMap(\.self) {
            if row.count != table.columns.count { problems.append("a row of \(row.count) in a table of \(table.columns.count)") }
            for cell in row { look(at: cell) }
          }
        case .columns(let columns):
          if columns.map(\.share).reduce(0, +) != 1000 { problems.append("columns that do not fill their row") }
          for column in columns { look(at: column.blocks) }
        case .contents(let entries): links += entries.map(\.place)
        }
      }
    }
    for page in document.pages {
      places.append(.page(page.id))
      look(at: page.icon)
      if case .image(let file, _) = page.cover { pictures.insert(file.blob) }
      for property in page.properties { look(at: property.value) }
      look(at: page.blocks)
    }
    links += document.contents.map(\.place)
    if ids != Array(1...max(ids.count, 1)).prefix(ids.count).map(\.self) { problems.append("blocks out of order") }
    if Set(places).count != places.count { problems.append("two places of one name") }
    problems += Set(links).subtracting(places).map { "a link to nowhere: \($0)" }
    if Set(document.pictures.map(\.blob)) != pictures || document.pictures.count != pictures.count { problems.append("other pictures than are drawn") }
    return problems
  }

  /// The blocks as lines.
  static func lines(_ blocks: [PrintBlock]) -> [String] {
    blocks.flatMap { block -> [String] in
      let inset = String(repeating: "  ", count: block.indent)
      func nested(_ blocks: [PrintBlock]) -> [String] { lines(blocks).map { inset + "| " + $0 } }
      switch block.content {
      case .paragraph(let text): return [inset + text.plain]
      case .heading(let text, let level): return [inset + String(repeating: "#", count: level) + " " + text.plain]
      case .item(let text, .bullet(let level)): return [inset + "•\(level) " + text.plain]
      case .item(let text, .number(let number)): return [inset + number + ". " + text.plain]
      case .item(let text, .checkbox(let isOn)): return [inset + (isOn ? "[x] " : "[ ] ") + text.plain]
      case .item(let text, .toggle): return [inset + "▾ " + text.plain]
      case .quote(let text, let blocks): return [inset + "> " + text.plain] + nested(blocks)
      case .callout(let text, _, let color, let blocks): return [inset + "!\(color?.rawValue ?? "") " + text.plain] + nested(blocks)
      case .code(let text, let language, _): return [inset + "`\(language ?? "")` " + text]
      case .divider: return [inset + "---"]
      case .picture(let file, let width, _, let caption, _): return [inset + "picture \(file.name) \(width ?? 0) " + caption.plain]
      case .file(let file, _): return [inset + "file \(file.name)"]
      case .bookmark(let url, let title, _, _): return [inset + "bookmark \(url) \(title)"]
      case .pageLink(let title, _, let link): return [inset + (link == nil ? "page " : "→ ") + title]
      case .table(let table):
        return ([table.header].compactMap(\.self) + table.rows).map { row in inset + row.map(\.plain).joined(separator: " | ") }
          + (table.note.map { [inset + "(" + $0 + ")"] } ?? [])
      case .columns(let columns): return columns.flatMap { [inset + "column \($0.share)"] + nested($0.blocks) }
      case .contents(let entries): return entries.map { inset + "- " + String(repeating: "  ", count: $0.depth) + $0.title }
      }
    }
  }

  @Test func shouldResolveEverythingARendererNeeds() async throws {
    let rich = try await RichWorkspace.make()
    let document = try await rich.desk.printed(.workspace)
    expectNone(Self.problems(in: document))
    #expect(document.title == "Workspace" && document.language == "en")
    #expect(document.pages.map(\.title) == ["Home", "Guide: Start / Here", "Tasks", "Write, \"quoted\"", "Archive", "Old Notes", "People"])
    #expect(document.pages.map(\.depth) == [0, 1, 1, 2, 0, 1, 0])
    #expect(document.contents.map(\.title) == ["Home", "Guide: Start / Here", "First Steps!", "Tasks", "Write, \"quoted\"", "Archive", "Old Notes", "People"])
    #expect(document.contents.map(\.depth) == [0, 1, 2, 1, 2, 0, 1, 0])
    #expect(
      Self.lines(document.pages[0].blocks) == [
        "See Guide: Start / Here and Guide: Start / Here by Mar 9, 2026, red", "picture Sea & Sky.png 500 The sea", "file Report.pdf", "1. One", "  a. Inner", "2. Two", "[x] Done",
        "! Careful", "| Inside", "→ Tasks", "Name | Status", "Read | To Do", "Write, \"quoted\" | Doing", "column 300", "| Left", "column 700", "| Right",
      ])
    #expect(document.pages[0].tags.map(\.name) == ["work", "two words"])
    #expect(document.pages[3].properties.map { "\($0.name): \($0.value.plain)" }.prefix(4) == ["Notes: Two bold\nlines", "Points: 2.5", "Priority: High", "Labels: Work Home"])
    #expect(document.warnings.map(\.code) == [.databaseViews, .savedViews])
    let bare = try await rich.desk.printed(.workspace) { options in
      options.includesProperties = false
      options.includesAttachments = false
    }
    #expect(bare.pictures.isEmpty && bare.pages[0].tags.isEmpty && bare.pages[0].cover == nil && bare.pages[3].properties.isEmpty)
    #expect(bare.warnings.map(\.code) == [.databaseViews, .savedViews, .attachmentsLeftOut])
    #expect(Self.lines(bare.pages[0].blocks)[1] == "file Sea & Sky.png")
  }

  @Test func shouldSayTheWordsOfACardWithoutItsTarget() async throws {
    let desk = try TestDesk()
    let picture = Block.with(.image) { $0.caption = "Still on its way" }
    let script = Block.with(.bookmark) { attributes in
      attributes.url = "javascript:alert(1)"
      attributes.linkTitle = "Card"
      attributes.caption = "Why"
    }
    let bookmark = Block.with(.bookmark) { $0.url = "https://example.com" }
    let page = try await desk.addPage("Page", [picture, Block(.image), script, Block(.bookmark), bookmark].map { BlockBranch($0) })
    let blocks = try await desk.printed(.pages([page], withSubpages: true)).pages[0].blocks
    #expect(Self.lines(blocks) == ["Still on its way", "Card\nWhy", "bookmark https://example.com "])
    #expect(blocks.map(\.anchor) == [picture.id, script.id, bookmark.id])
  }

  @Test func shouldSayWhereANarrowPictureStands() async throws {
    let desk = try TestDesk()
    let pictures = BlockAlignment.allCases.map { alignment in
      Block.with(.image) { attributes in
        attributes.file = FileReference(blob: .random(), name: "Sea.png", type: "public.png", bytes: 5)
        attributes.alignment = alignment
      }
    }
    let page = try await desk.addPage("Page", pictures.map { BlockBranch($0) })
    let blocks = try await desk.printed(.pages([page], withSubpages: true)).pages[0].blocks
    let places = blocks.map { block in if case .picture(_, _, let alignment, _, _) = block.content { alignment } else { BlockAlignment?.none } }
    #expect(places == [.leading, .center, .trailing])
  }

  @Test func shouldNumberListsAsThePageDoes() async throws {
    let desk = try TestDesk()
    func item(_ type: BlockType, _ text: String, _ children: [BlockBranch] = []) -> BlockBranch { BlockBranch(.text(type, text), children) }
    let page = try await desk.addPage(
      "Lists",
      [
        item(.numbered, "a", [item(.numbered, "b", [item(.numbered, "c"), item(.numbered, "d")]), item(.bulleted, "e", [item(.bulleted, "f"), item(.numbered, "g")])]),
        item(.numbered, "h"),
        item(.paragraph, "i"), item(.numbered, "j"), item(.toggle, "k", [item(.quote, "l", [item(.numbered, "m")])]),
        BlockBranch(.with(.callout, "n") { $0.color = .red }, [item(.heading2, "o")]),
      ])
    let document = try await desk.printed(.pages([page], withSubpages: true))
    expectNone(Self.problems(in: document))
    #expect(
      Self.lines(document.pages[0].blocks) == [
        "1. a", "  a. b", "    i. c", "    ii. d", "  •0 e", "    •1 f", "    a. g", "2. h", "i", "1. j", "▾ k", "  > l", "  | 1. m", "!red n", "| ## o",
      ])
    #expect(document.contents == [PrintEntry(title: "o", depth: 0, isPage: false, place: document.contents[0].place)], "one page needs no entry of its own")
  }

  @Test func shouldListHeadingsWithoutGaps() async throws {
    let desk = try TestDesk()
    let headings: [(BlockType, String)] = [(.heading3, "A"), (.heading1, "B"), (.heading3, "C"), (.heading2, "D"), (.heading3, "E"), (.heading1, " ")]
    let page = try await desk.addPage("Page", [BlockBranch(Block(.contents))] + headings.map { BlockBranch(.text($0, $1)) } + [BlockBranch(.text(.paragraph, "x"))])
    let document = try await desk.printed(.pages([page], withSubpages: false))
    #expect(Self.lines(document.pages[0].blocks).prefix(5) == ["- A", "- B", "-   C", "-   D", "-     E"])
    #expect(document.contents.map(\.depth) == [0, 0, 1, 1, 2])
    #expect(document.pages[0].blocks.map(\.keepsWithNext) == [false, true, true, true, true, true, true, false])
  }

  @Test func shouldDivideARowAmongItsColumns() {
    #expect(PrintBuilder.shares([nil, nil, nil]) == [334, 333, 333])
    #expect(PrintBuilder.shares([300, 700]) == [300, 700])
    #expect(PrintBuilder.shares([250, nil]) == [250, 750])
    #expect(PrintBuilder.shares([900, 900]) == [500, 500])
    #expect(PrintBuilder.shares([1000, nil]).reduce(0, +) == 1000)
    #expect(PrintBuilder.shares([1000, nil])[1] > 100)
    #expect(PrintBuilder.shares([-5, 0]) == [500, 500])
    #expect(PrintBuilder.shares([]) == [])
  }

  @Test func shouldSayHowManyRowsATableLeavesOut() async throws {
    let tasks = try await TaskDatabase.make()
    for index in 0..<5 { try await tasks.add("Row \(index)") }
    let page = try await tasks.desk.addPage("Page", [BlockBranch(.with(.databaseView) { $0.page = tasks.id })])
    let document = try await tasks.desk.printed(.workspace) { $0.rowLimit = 2 }
    expectNone(Self.problems(in: document))
    for id in [page, tasks.id] {
      let blocks = try #require(document.pages.first { $0.id == id }).blocks
      #expect(Self.lines(blocks).last == "(2 of 5 rows)")
    }
    #expect(document.warnings.first { $0.code == .shortenedTables }?.pages.count == 2)
    let files = try await tasks.desk.export(.workspace) { $0.rowLimit = 2 }
    #expect(try files.text("Page.md").hasSuffix("|\n\n2 of 5 rows\n"))
    #expect(files.warning(.shortenedTables)?.count == 1)
    #expect(try CSVReader.read(files.data("Tasks.csv")).rows.count == 6)
  }

  @Test func shouldGiveEveryPictureItsFile() async throws {
    let rich = try await RichWorkspace.make()
    let document = try await rich.desk.printed(.workspace)
    #expect(Set(document.pictures.map(\.blob)) == [rich.picture.blob, rich.icon])
    let found = try await rich.desk.exporter().pictures(of: document, fetching: nil)
    #expect(found.missing == [] && Set(found.urls.keys) == [rich.picture.blob, rich.icon])
    let lost = FileReference(blob: .random(), name: "Lost.png", type: "public.png", bytes: 5)
    let page = try await rich.desk.addPage("Page", [BlockBranch(.with(.image) { $0.file = lost })])
    let second = try await rich.desk.printed(.pages([page], withSubpages: false))
    #expect(try await rich.desk.exporter().pictures(of: second, fetching: nil).missing == [MissingAttachment(id: lost.blob, name: "Lost.png")])
  }
}
