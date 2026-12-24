import Foundation

/// A page, folder or database while it is put together. Nodes name one another by their place in the list.
struct ImportNode {
  let id: PageID
  var variant: PageVariant
  /// Nil at the top of what is imported.
  var parent: Int?
  /// What its file is called; the file itself may know a better title.
  var name: String
  /// The folder it was found in.
  let folder: String
  /// Whether the owner gave its file or folder another name after the export.
  var isRenamed = false
  /// Its text, and the tables of a database, the whole one first.
  var file: Int?
  var tables = [Int]()
  /// Its place in the app's own record of the export.
  var item: Int?
  var content = ImportedPage()
  var table: ImportedTable?
  /// Where a row stands in its table.
  var row: Int?
  var cells: [PropertyID: CellValue] = [:]
  var database: DatabaseContent?
  /// Whether its file could be read.
  var isRead = true
}

/// What a page's file says.
struct ImportedPage {
  /// Nil when the file has none of its own.
  var title: String?
  var icon: PageIcon?
  var cover: PageCover?
  var summary: String?
  /// Nil when the file says nothing of them, which is not the same as none.
  var tags: [String]?
  var createdAt: Int64?
  var editedAt: Int64?
  var layout = PageLayout()
  var isLocked = false
  /// What its front matter says beyond that, shown before everything else.
  var table: BlockBranch?
  var branches = [BlockBranch]()
  /// Databases shown in the page.
  var tables = [HTMLTable]()
  /// The database each of their blocks gives way to.
  var views: [BlockID: Int] = [:]
  /// A row's values as its own file gives them.
  var values = [(column: HTMLTable.Column, cell: ImportCell)]()
  /// The same by the place of the column, for a row of the app's own export.
  var fields: [Int: String] = [:]
  /// The pages it names, in the order of the text.
  var mentions = [Int]()
  /// Whether it is the list of contents of a site the app wrote.
  var isIndex = false
  /// Whether the file is byte for byte what the app's own record says it wrote.
  var isUnchanged = false
  /// Whether the file still begins with what the app writes about a page, so that what is missing there was taken out.
  var hasHead = false
  /// What the file said when the app wrote it, for one that was changed.
  var told: [BlockBranch]?
  /// The blocks of a web page that have names.
  var anchors: [String: BlockID] = [:]
  /// The headings links in other files lead to, by the names they had when the app wrote them.
  var headings: HeadingNames?
  /// Blocks the app's own record has, which are not read as anything else than they are.
  var kept = Set<BlockID>()
}

extension [ImportNode] {
  /// A page in more pages than this is put beside the one it was in. What goes over pages in pages calls itself for every level.
  private static let deepest = 100

  /// Whoever is in itself goes to `top` instead.
  mutating func breakLoops(top: Int?) {
    var isSettled = [Bool](repeating: false, count: count)
    var turn = [Int](repeating: -1, count: count)
    for start in indices {
      var next: Int? = start
      while let node = next, !isSettled[node] {
        if turn[node] == start {
          self[node].parent = node == top ? nil : top
          break
        }
        turn[node] = start
        next = self[node].parent
      }
      next = start
      while let node = next, !isSettled[node] {
        isSettled[node] = true
        next = self[node].parent
      }
    }
  }

  /// Gives the pages that were moved up. A row stays in its database.
  mutating func raiseDeepest() -> [Int] {
    var levels = [Int](repeating: -1, count: count)
    var moved = [Int]()
    for start in indices where levels[start] < 0 {
      var way = [Int]()
      var next: Int? = start
      while let node = next, levels[node] < 0 {
        way.append(node)
        next = self[node].parent
      }
      for node in way.reversed() {
        levels[node] = self[node].parent.map { levels[$0] + 1 } ?? 0
        guard levels[node] > Self.deepest, var parent = self[node].parent, self[parent].variant != .database else { continue }
        while levels[parent] >= Self.deepest || self[parent].variant == .database, let above = self[parent].parent { parent = above }
        self[node].parent = parent
        levels[node] = levels[parent] + 1
        moved.append(node)
      }
    }
    return moved
  }
}
