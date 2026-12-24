import FolioCore
import Foundation

/// The pages an import brings, each after the one it is in, so that a folded page is passed over in one step however much is inside it.
nonisolated struct ImportOutline: Equatable, Sendable {
  struct Line: Identifiable, Equatable, Sendable {
    /// Its place among all lines. Page ids will not do: two files can hold the same pages.
    let id: Int
    let title: String
    let icon: PageIcon?
    let variant: PageVariant
    let rows: Int
    let depth: Int
    /// The next line that is not inside this page.
    fileprivate(set) var end: Int

    var hasChildren: Bool { end > id + 1 }
  }

  /// An outline this short is shown whole.
  private static let unfoldedLines = 40

  private(set) var lines: [Line] = []

  var isEmpty: Bool { lines.isEmpty }
  var roots: [Line] { lines.filter { $0.depth == 0 } }

  mutating func add(_ entries: [ImportPlan.Entry]) {
    var waiting = entries.reversed().map { (entry: $0, depth: 0) }
    while let (entry, depth) = waiting.popLast() {
      append(entry.title, entry.icon, entry.variant, rows: entry.rows, depth: depth)
      waiting += entry.children.reversed().map { ($0, depth + 1) }
    }
    close()
  }

  mutating func add(_ bundle: ContentBundle) {
    let inside = Dictionary(grouping: bundle.pages.values.map(\.page).filter { $0.place.container.parent != nil }) { $0.place.container.parent }
      .mapValues { pages in pages.sorted { ($0.place.rank, $0.id) < ($1.place.rank, $1.id) } }
    var waiting = bundle.roots.reversed().compactMap { bundle.pages[$0]?.page }.map { (page: $0, depth: 0) }
    var seen = Set<PageID>()
    while let (page, depth) = waiting.popLast() {
      guard seen.insert(page.id).inserted else { continue }
      let children = inside[page.id] ?? []
      let isDatabase = page.variant == .database
      append(page.title, page.icon, page.variant.known ?? .page, rows: isDatabase ? children.count : 0, depth: depth)
      // Rows are counted, not listed; the pages in them stand under the database.
      waiting += (isDatabase ? children.flatMap { inside[$0.id] ?? [] } : children).reversed().map { ($0, depth + 1) }
    }
    close()
  }

  mutating func add(_ other: ImportOutline) {
    let offset = lines.count
    lines += other.lines.map { line in
      Line(id: line.id + offset, title: line.title, icon: line.icon, variant: line.variant, rows: line.rows, depth: line.depth, end: line.end + offset)
    }
  }

  func visible(open: Set<Int>) -> [Line] {
    var visible = [Line]()
    var next = 0
    while next < lines.count {
      let line = lines[next]
      visible.append(line)
      next = open.contains(line.id) ? next + 1 : line.end
    }
    return visible
  }

  /// All of a short outline, and otherwise what a single outermost page holds.
  var openAtFirst: Set<Int> {
    if lines.count <= Self.unfoldedLines { return parents }
    let roots = roots
    return roots.count == 1 ? Set(roots.map(\.id)) : []
  }

  var parents: Set<Int> { Set(lines.filter(\.hasChildren).map(\.id)) }

  private mutating func append(_ title: String, _ icon: PageIcon?, _ variant: PageVariant, rows: Int, depth: Int) {
    // A picture among the files is not in the workspace yet, where an icon would be read from.
    let shown: PageIcon? = if case .image = icon { nil } else { icon }
    lines.append(Line(id: lines.count, title: title, icon: shown, variant: variant, rows: rows, depth: depth, end: lines.count + 1))
  }

  private mutating func close() {
    var open = [Int]()
    for index in lines.indices {
      while let last = open.last, lines[last].depth >= lines[index].depth { lines[open.removeLast()].end = index }
      open.append(index)
    }
    for index in open { lines[index].end = lines.count }
  }
}
