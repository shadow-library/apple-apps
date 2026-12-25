/// What pages are inside of, read for many pages a level at a time. Moves made on two devices can put pages inside one another, and a page can outlive its
/// parent. Such a page counts as being at the top of the workspace, the same one on every device and in every list, and nothing is written.
struct PageAncestry: Sendable {
  private(set) var stubs: [PageID: PageStub] = [:]
  /// The pages shown at the top although their place names a parent.
  private(set) var tops: Set<PageID> = []
  private(set) var standings: [PageID: PageStanding] = [:]

  init() {}

  init(of pages: some Sequence<PageID>, in reads: IndexReads) throws(FolioError) {
    try self.init(completing: try reads.stubs(of: pages), in: reads)
  }

  /// Reads the pages above the given ones that are not among them.
  init(completing given: [PageStub], in reads: IndexReads) throws(FolioError) {
    stubs = Dictionary(given.map { ($0.id, $0) }) { first, _ in first }
    var asked = Set<PageID>()
    var missing = Set(given.compactMap(\.container.parent)).filter { stubs[$0] == nil }
    while !missing.isEmpty {
      let found = try reads.stubs(of: missing)
      asked.formUnion(missing)
      for stub in found { stubs[stub.id] = stub }
      missing = Set(found.compactMap(\.container.parent)).filter { stubs[$0] == nil && !asked.contains($0) }
    }
    settle()
  }

  /// Nil for a page at the top.
  func parent(of id: PageID) -> PageID? { tops.contains(id) ? nil : stubs[id]?.container.parent }

  /// The pages a page is inside, outermost first.
  func path(of id: PageID) -> [PageStub] {
    var path = [PageStub]()
    var next = parent(of: id)
    while let current = next, let stub = stubs[current] {
      path.append(stub)
      next = parent(of: current)
    }
    return path.reversed()
  }

  func isInside(_ id: PageID, _ ancestor: PageID) -> Bool {
    var next = parent(of: id)
    while let current = next {
      if current == ancestor { return true }
      next = parent(of: current)
    }
    return false
  }

  /// Whether it, or a page it is inside, is at the top only because the page it was in is gone.
  func hasLostParent(_ id: PageID) -> Bool {
    let outermost = path(of: id).first ?? stubs[id]
    return outermost?.container.parent.map { stubs[$0] == nil } ?? false
  }

  func standing(of id: PageID) -> PageStanding { standings[id] ?? .absent }
  func isLive(_ id: PageID) -> Bool { standing(of: id) == .live }

  private mutating func settle() {
    for start in stubs.keys where standings[start] == nil {
      var path = [PageID]()
      var steps = [PageID: Int]()
      var next: PageID? = start
      while let id = next, let stub = stubs[id], standings[id] == nil, steps[id] == nil {
        steps[id] = path.count
        path.append(id)
        next = stub.container.parent
      }
      var downward = Array(path.reversed())
      if let next, let first = steps[next] {
        let top = top(ofLoop: path[first...])
        let step = steps[top] ?? first
        tops.insert(top)
        downward = path[first...step].reversed() + path[(step + 1)...].reversed() + path[..<first].reversed()
      } else if let next, stubs[next] == nil, let last = path.last {
        tops.insert(last)
      }
      for id in downward {
        guard let stub = stubs[id] else { continue }
        standings[id] = standing(of: stub, under: parent(of: id).map(standing(of:)))
      }
    }
  }

  private func standing(of stub: PageStub, under parent: PageStanding?) -> PageStanding {
    if stub.trashedAt != nil { return .trashed(through: stub.id) }
    if let parent { return parent }
    if case .template(let id) = stub.container { return .template(id) }
    return .live
  }

  /// A trashed page keeps the whole loop in the trash with it; a row is the last to leave its database.
  private func top(ofLoop loop: ArraySlice<PageID>) -> PageID {
    let trashed = loop.filter { stubs[$0]?.trashedAt != nil }
    let pages = loop.filter { stubs[$0]?.summary.isRow == false }
    return (trashed.min() ?? pages.min() ?? loop.min()) ?? loop[loop.startIndex]
  }
}
