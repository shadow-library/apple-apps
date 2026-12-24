import Foundation

/// Finds the page of each row of a table. An export does not say which is which where names repeat, so the values decide, and after them the order.
struct RowMatcher {
  struct Page {
    let node: Int
    let title: String
    let values: [Int: String]
  }

  /// How many of one name are compared with one another by their values.
  private static let compared = 60

  /// How many rows had to be guessed.
  private(set) var guesses = 0

  mutating func match(_ table: inout ImportedTable, with pages: [Page]) {
    var taken = Set(table.rows.compactMap(\.node))
    for key in [Self.exact, Self.loose] {
      let open = table.rows.indices.filter { table.rows[$0].node == nil }
      let free = pages.filter { !taken.contains($0.node) }
      guard !open.isEmpty, !free.isEmpty else { return }
      let rowsByName = Dictionary(grouping: open) { key(table.rows[$0].title) }
      let pagesByName = Dictionary(grouping: free) { key($0.title) }
      for (name, rows) in rowsByName.sorted(by: { $0.value[0] < $1.value[0] }) {
        guard let pages = pagesByName[name] else { continue }
        for (row, page) in pair(rows, pages, table) {
          table.rows[row].node = page
          taken.insert(page)
        }
      }
    }
  }

  private mutating func pair(_ rows: [Int], _ pages: [Page], _ table: ImportedTable) -> [(row: Int, page: Int)] {
    guard rows.count > 1 || pages.count > 1 else { return [(rows[0], pages[0].node)] }
    func values(_ row: Int) -> [Int: String] {
      Dictionary(uniqueKeysWithValues: table.rows[row].cells.enumerated().map { ($0, Self.comparable($1.plain)) }.filter { !$0.1.isEmpty })
    }
    var pairs = [(row: Int, page: Int)]()
    var byValues = Dictionary(grouping: pages.indices) { pages[$0].values }
    var open = [Int]()
    for row in rows {
      let key = values(row)
      guard var same = byValues[key], let page = same.first else {
        open.append(row)
        continue
      }
      if same.count > 1 { guesses += 1 }
      same.removeFirst()
      byValues[key] = same
      pairs.append((row, pages[page].node))
    }
    var free = byValues.values.joined().sorted()
    if open.count == 1, free.count == 1 { return pairs + [(open[0], pages[free[0]].node)] }
    for row in open where !free.isEmpty {
      let own = values(row)
      func likeness(_ page: Int) -> Int { pages[page].values.reduce(0) { $0 + (own[$1.key] == $1.value ? 1 : -1) } }
      let best = free.count > Self.compared ? free[0] : free.max { (likeness($0), $1) < (likeness($1), $0) } ?? free[0]
      free.removeAll { $0 == best }
      guesses += 1
      pairs.append((row, pages[best].node))
    }
    return pairs
  }

  /// A value without the paths in it, which start from the table in one file and from the page in the other.
  static func comparable(_ value: String) -> String {
    if let names = LinkedNames.pages(in: value) { return exact(names.map(\.title).joined(separator: ", ")) }
    guard value.contains("/") else { return exact(value) }
    return exact(value.split(separator: ",").map { ImportPath.name(of: String($0)) }.joined(separator: ","))
  }

  /// A title without what files do not keep of it.
  static func exact(_ title: String) -> String {
    title.withoutControls.split(whereSeparator: \.isWhitespace).joined(separator: " ").trimmingCharacters(in: .whitespaces).precomposedStringWithCanonicalMapping
  }

  /// A name as a file can have it: letters and digits alone. A page without a name is called Untitled.
  private static func loose(_ title: String) -> String {
    let letters = String(title.precomposedStringWithCanonicalMapping.lowercased().filter { $0.isLetter || $0.isNumber || $0.isEmoji })
    return letters == "untitled" ? "" : letters
  }
}
