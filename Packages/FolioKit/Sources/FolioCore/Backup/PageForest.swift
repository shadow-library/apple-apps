import ShadowCore

/// Every page sorted into where it belongs. A page whose parent is gone and a loop of moves count as outermost, so that no page is left out unseen.
struct PageForest {
  /// Pages outside templates and the trash, each before what is inside it, every level in its order.
  private(set) var live = [PageRecord]()
  /// The outermost of `live`.
  private(set) var roots = [PageID]()
  /// The pages of the templates that are there, without what is in the trash, each before what is inside it.
  private(set) var templated = [PageRecord]()
  private(set) var trashed = 0

  init(in reads: IndexReads) throws(FolioError) {
    self.init(try reads.all(PageRecord.self), templates: Set(try reads.templates().map(\.id)))
  }

  init(_ pages: [PageRecord], templates: Set<TemplateID>) {
    let known = Dictionary(pages.map { ($0.id, $0) }) { first, _ in first }
    let inside = Dictionary(grouping: known.values, by: \.place.container).mapValues { $0.sorted { ($0.place.rank, $0.id) < ($1.place.rank, $1.id) } }
    var seen = Set<PageID>()

    func walk(_ root: PageRecord) -> (kept: [PageRecord], trashed: Int) {
      var kept = [PageRecord]()
      var trashed = 0
      var stack = [(page: root, isTrashed: false)]
      while let (page, isInTrash) = stack.popLast() {
        guard seen.insert(page.id).inserted else { continue }
        let isTrashed = isInTrash || page.trashedAt != nil
        if isTrashed { trashed += 1 } else { kept.append(page) }
        for child in ((inside[.page(page.id)] ?? []) + (inside[.database(page.id)] ?? [])).reversed() { stack.append((child, isTrashed)) }
      }
      return (kept, trashed)
    }

    func add(_ root: PageRecord) {
      let found = walk(root)
      live += found.kept
      trashed += found.trashed
      if found.kept.first?.id == root.id { roots.append(root.id) }
    }

    for id in inside.keys.compactMap({ if case .template(let id) = $0 { id } else { nil } }).sorted() {
      for page in inside[.template(id)] ?? [] {
        let found = walk(page).kept
        if templates.contains(id) { templated += found }
      }
    }
    for page in inside[.workspace] ?? [] { add(page) }
    let rest = known.values.sorted { $0.id < $1.id }
    for page in rest where page.place.container.parent.map({ known[$0] == nil }) ?? false { add(page) }
    for page in rest where !seen.contains(page.id) { if let start = Self.loop(from: page, in: known).min(by: { $0.id < $1.id }) { add(start) } }
  }

  /// The pages that are inside one another, found by going outwards from a page that no outermost one leads to.
  private static func loop(from page: PageRecord, in known: [PageID: PageRecord]) -> [PageRecord] {
    var path = [page]
    var places = [page.id: 0]
    while let next = path[path.count - 1].place.container.parent.flatMap({ known[$0] }) {
      if let start = places[next.id] { return Array(path[start...]) }
      places[next.id] = path.count
      path.append(next)
    }
    return path
  }
}
