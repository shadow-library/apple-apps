import FolioCore
import Foundation
import ShadowCore
import ShadowSync
import Testing

@testable import Folio

@MainActor
@Suite("ImportOutline", TestTimeLimit.quick)
struct ImportOutlineTests {
  /// Folder [ One [ Two, Three ] ], Database [ row, row [ Inside ] ], Last
  private static func bundle() -> ContentBundle {
    var ranks = Rank.between(nil, nil, count: 10)?.makeIterator()
    func page(_ title: String, _ variant: PageVariant = .page, in container: PageContainer = .workspace, icon: PageIcon? = nil) -> PageRecord {
      PageRecord(id: PageID(UUID.v7()), variant: variant, createdAt: 0, title: title, icon: icon, place: PagePlace(container, rank: ranks?.next() ?? .first))
    }
    let folder = page("Folder", .folder)
    let one = page("One", in: .page(folder.id), icon: .emoji("🌿"))
    let database = page("Database", .database, icon: .image(BlobID.random()))
    let row = page("Second row", in: .database(database.id))
    let last = page("Last")
    let pages = [
      folder, one, page("Two", in: .page(one.id)), page("Three", in: .page(one.id)), database, page("First row", in: .database(database.id)), row,
      page("Inside", in: .page(row.id)), last,
    ]
    return ContentBundle(roots: [folder.id, database.id, last.id], pages: Dictionary(uniqueKeysWithValues: pages.map { ($0.id, PageContent($0)) }))
  }

  private var outline: ImportOutline {
    var outline = ImportOutline()
    outline.add(Self.bundle())
    return outline
  }

  @Test("should list every page after the one it is in, with rows counted and the pages in them under the database")
  func shouldListThePages() {
    let lines = outline.lines
    #expect(lines.map(\.title) == ["Folder", "One", "Two", "Three", "Database", "Inside", "Last"])
    #expect(lines.map(\.depth) == [0, 1, 2, 2, 0, 1, 0])
    #expect(lines.map(\.hasChildren) == [true, true, false, false, true, false, false])
    #expect(lines.first { $0.title == "Database" }?.rows == 2)
    #expect(outline.roots.map(\.title) == ["Folder", "Database", "Last"])
  }

  @Test("should keep an emoji and leave out a picture, which is not in the workspace yet")
  func shouldLeaveOutPictures() {
    let icons = Dictionary(uniqueKeysWithValues: outline.lines.map { ($0.title, $0.icon) })
    #expect(icons["One"] == .emoji("🌿"))
    #expect(icons["Database"] == .some(nil))
  }

  @Test("should show what is inside a page only while it and those around it are open")
  func shouldFold() {
    let outline = outline
    #expect(outline.visible(open: []).map(\.title) == ["Folder", "Database", "Last"])
    #expect(outline.visible(open: [0]).map(\.title) == ["Folder", "One", "Database", "Last"])
    #expect(outline.visible(open: [1]).map(\.title) == ["Folder", "Database", "Last"])
    #expect(outline.visible(open: outline.parents).count == outline.lines.count)
    #expect(outline.openAtFirst == outline.parents)
  }

  @Test("should put one outline after another without mixing them up")
  func shouldJoin() {
    var both = outline
    both.add(outline)
    #expect(both.lines.map(\.id) == Array(0..<14))
    #expect(both.visible(open: [7]).map(\.title) == ["Folder", "Database", "Last", "Folder", "One", "Database", "Last"])
  }

  @Test("should open only the single outermost page of a long outline")
  func shouldKeepALongOutlineShut() {
    let root = PageRecord(id: PageID(UUID.v7()), createdAt: 0, title: "Root", place: PagePlace(.workspace, rank: .first))
    let ranks = Rank.between(nil, nil, count: 60) ?? []
    let inside = ranks.enumerated().map { PageRecord(id: PageID(UUID.v7()), createdAt: 0, title: "\($0)", place: PagePlace(.page(root.id), rank: $1)) }
    var one = ImportOutline()
    one.add(ContentBundle(roots: [root.id], pages: Dictionary(uniqueKeysWithValues: ([root] + inside).map { ($0.id, PageContent($0)) })))
    #expect(one.openAtFirst == [0])
    one.add(outline)
    #expect(one.openAtFirst.isEmpty)
  }
}
