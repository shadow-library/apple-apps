import Foundation

extension SetImport {
  /// The pages as they are to be written, the outermost at the top of a workspace.
  mutating func bundle() throws -> ContentBundle {
    settlePlaces()
    let shown = shownNodes()
    var finisher = BlockFinisher(self, shown: shown)
    var bundle = ContentBundle()
    let ranks = ranks(of: shown)
    for node in nodes.indices where shown[node] {
      try Task.checkCancellation()
      let page = nodes[node]
      let created = page.content.createdAt ?? moment.millis
      var record = PageRecord(
        id: page.id, variant: page.variant, createdAt: created, title: title(of: node), icon: page.content.icon, cover: page.content.cover,
        place: PagePlace(container(of: node), rank: ranks[node] ?? .first), summary: page.content.summary ?? "", editedAt: max(page.content.editedAt ?? created, created),
        layout: page.content.layout)
      record.isLocked = page.content.isLocked
      if let own = page.item.flatMap({ item in self.record.flatMap { recorded?[$0.items[item]]?.page } }) {
        if record.icon == nil, own.hasUnknownIcon { record.keptIcon = own.keptIcon }
        if record.cover == nil, own.hasUnknownCover { record.keptCover = own.keptCover }
      }
      let branches = finisher.finished((page.content.table.map { [$0] } ?? []) + page.content.branches, of: node)
      bundle.pages[page.id] = PageContent(
        record, blocks: BlockTree(page.id, branches), tags: tags(of: node, in: &bundle), cells: page.cells.mapValues { finisher.finished($0) }, database: page.database)
      if page.parent == nil { bundle.roots.append(page.id) }
    }
    bundle.roots.sort { (bundle.pages[$0]?.page.place.rank ?? .first) < (bundle.pages[$1]?.page.place.rank ?? .first) }
    for (node, count) in finisher.lost.sorted(by: { $0.key < $1.key }) { notes.add(.linkTargetMissing, path(of: node), count: count) }
    return bundle
  }

  /// A row is always a page. A database or folder among rows goes to where their database is.
  private mutating func settlePlaces() {
    for node in nodes.indices where nodes[node].variant != .page {
      while let parent = nodes[node].parent, nodes[parent].variant == .database { nodes[node].parent = nodes[parent].parent }
    }
    for node in nodes.raiseDeepest() { notes.add(.movedUp, path(of: node)) }
  }

  /// A page whose file could not be read is left out unless something is in it.
  private func shownNodes() -> [Bool] {
    var shown = nodes.map { node in
      node.row != nil || (node.isRead && (node.variant != .database || node.file != nil || node.item != nil || node.table.map { !$0.columns.isEmpty || !$0.rows.isEmpty } ?? false))
    }
    for node in nodes.indices where shown[node] {
      var next = nodes[node].parent
      while let current = next, !shown[current] {
        shown[current] = true
        next = nodes[current].parent
      }
    }
    return shown
  }

  private func container(of node: Int) -> PageContainer {
    guard let parent = nodes[node].parent else { return .workspace }
    return nodes[parent].variant == .database ? .database(nodes[parent].id) : .page(nodes[parent].id)
  }

  /// Rows as their table has them; other pages as the app's own record has them, then as the page they are in names them, then by name.
  private func ranks(of shown: [Bool]) -> [Int: Rank] {
    var ranks = [Int: Rank]()
    let listed = Dictionary(contents.enumerated().map { ($1, $0) }) { first, _ in first }
    for (parent, children) in Dictionary(grouping: nodes.indices.filter { shown[$0] }, by: { nodes[$0].parent }) {
      let mentions = parent.map { nodes[$0].content.mentions } ?? []
      let mentioned = Dictionary(mentions.enumerated().map { ($1, $0) }) { first, _ in first }
      let names = Dictionary(uniqueKeysWithValues: children.map { ($0, title(of: $0)) })
      let isDatabase = parent.map { nodes[$0].variant == .database } ?? false
      func turn(_ node: Int) -> (Int, Int) {
        isDatabase ? (nodes[node].row ?? .max, 0) : (nodes[node].item ?? .max, mentioned[node] ?? listed[node].map { mentions.count + $0 } ?? .max)
      }
      let sorted = children.sorted { first, second in
        let (left, right) = (turn(first), turn(second))
        if left != right { return left < right }
        let (name, other) = (names[first] ?? "", names[second] ?? "")
        return name == other ? first < second : ImportPath.precedes(name, other)
      }
      for (node, rank) in zip(sorted, Rank.between(nil, nil, count: sorted.count) ?? []) { ranks[node] = rank }
    }
    return ranks
  }

  private mutating func tags(of node: Int, in bundle: inout ContentBundle) -> [TagID] {
    var ids = [TagID]()
    func add(_ text: String) throws(FolioError) -> TagID {
      let name = try TagName.valid(text)
      let id = TagName.id(for: name)
      if bundle.tags[id] == nil { bundle.tags[id] = TagRecord(id: id, name: name, color: tagColors[TagName.folded(name)] ?? .gray) }
      return id
    }
    let named = Set((nodes[node].database?.views ?? []).flatMap(\.namedTags))
    for tag in named.isEmpty ? [] : record?.tags.values.sorted(by: { $0.id < $1.id }) ?? [] where named.contains(TagName.id(for: tag.name)) { _ = try? add(tag.name) }
    for text in nodes[node].content.tags ?? [] {
      do {
        let id = try add(text)
        if !ids.contains(id) { ids.append(id) }
      } catch {
        if error.reason == .tagNameLong { notes.add(.tagLeftOut, path(of: node), text) }
      }
    }
    return ids
  }
}
