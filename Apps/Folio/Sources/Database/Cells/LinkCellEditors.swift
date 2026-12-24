import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Chooses related rows, and makes a new one in the other database.
struct RelationCellEditor: View {
  let cell: EditedCell
  let property: PropertyID
  @State private var linked: [PageID]
  @State private var names: [PageID: PageLabel]
  @State private var search: String
  @State private var isShown = false

  init(cell: EditedCell, property: PropertyID) {
    self.cell = cell
    self.property = property
    let pages = cell.value.linkedPages
    _linked = State(initialValue: pages)
    _names = State(initialValue: cell.lookup.labels(of: pages))
    _search = State(initialValue: cell.typed ?? "")
  }

  var body: some View {
    CellView(value: linked.isEmpty ? .empty : .pages(linked), field: cell.field, lookup: cell.lookup)
      .onAppear { isShown = true }
      .databasePopover(isPresented: $isShown, title: cell.title, closeIdentifier: DatabaseAccessibilityID.cellRelationDone) {
        if let database = cell.field.config.relatedDatabase {
          RowChoiceList(
            database: database, workspace: cell.changes.workspace, search: $search, chosen: linked, names: names, allowsCreating: true, choose: toggle, make: make)
        } else {
          Text("Choose the related database in the property’s settings.", tableName: "Database")
            .foregroundStyle(ShadowColor.textSecondary)
            .padding(Spacing.space4)
        }
      }
      .onChange(of: isShown) { _, shown in if !shown { cell.exit(.done) } }
      .onChange(of: cell.value) { _, value in linked = value.linkedPages }
  }

  private func toggle(_ page: PageID, _ label: PageLabel?) {
    names[page] = label
    let isLinked = linked.contains(page)
    if isLinked { linked.removeAll { $0 == page } } else { linked = cell.field.config.limitsToOne ? [page] : linked + [page] }
    let (property, key, rows, pages) = (property, cell.field.key, cell.rows, linked)
    cell.apply { writes in
      guard rows.count == 1, let row = rows.first else { return try await writes.set(pages.isEmpty ? nil : .relation(pages), of: key, in: rows) }
      return try await writes.toggleLink(to: page, of: property, in: row)
    }
    if cell.field.config.limitsToOne { isShown = false } else { search = "" }
  }

  private func make(_ title: String) {
    let (property, key, rows, pages) = (property, cell.field.key, cell.rows, linked)
    let limitsToOne = cell.field.config.limitsToOne
    search = ""
    cell.apply { writes in
      guard let first = rows.first else { return RowPatch() }
      let made = try await writes.addLinkedRow(titled: title, of: property, in: first)
      guard rows.count > 1 else { return made.patch }
      return try await writes.set(.relation(limitsToOne ? [made.row] : pages + [made.row]), of: key, in: rows)
    }
    if limitsToOne { isShown = false }
  }
}

nonisolated extension DatabaseLookup {
  /// The pages that are still there, by their ids.
  func labels(of pages: [PageID]) -> [PageID: PageLabel] {
    Dictionary(pages.compactMap { id in page(id).map { (id, $0) } }) { first, _ in first }
  }
}

/// The rows of a database to choose from, found by their titles. What is chosen comes first.
struct RowChoiceList: View {
  let database: PageID
  let workspace: FolioWorkspace
  @Binding var search: String
  let chosen: [PageID]
  let names: [PageID: PageLabel]
  var allowsCreating = false
  let choose: (PageID, PageLabel?) -> Void
  var make: (String) -> Void = { _ in }
  @State private var found = ReadObserver<RowChoices>()

  var body: some View {
    let choices = found.state.value?.rows ?? []
    let labels = names.merging(choices.map { ($0.id, $0.label) }) { _, new in new }
    ChoiceList(
      prompt: allowsCreating ? Text("Find or create a row", tableName: "Database") : Text("Find a row", tableName: "Database"), search: $search,
      items: ids(choices).map { .init(id: $0, name: DatabaseWords.title(of: labels[$0]), key: RowKey.make($0.uuid)) }, chosen: Set(chosen),
      isLoading: found.state.value == nil, hasMore: found.state.value?.hasMore == true,
      newItem: allowsCreating && found.state.value != nil ? NewChoice.name(search, among: choices.map(\.label.title)) : nil, choose: { choose($0, labels[$0]) }, make: make
    ) { id in
      LinkedRowLabel(item: LinkedRowItem(id: id, label: labels[id]), opens: false)
    }
    .task(id: search) {
      if found.state.value != nil { try? await Task.sleep(for: .milliseconds(120)) }
      guard !Task.isCancelled else { return }
      let (database, search) = (database, search)
      await found.run({ workspace.observe([.page]) { try RowChoices.load(of: database, matching: search, in: $0) } })
    }
  }

  private func ids(_ choices: [RowChoices.Choice]) -> [PageID] {
    guard search.isEmpty else { return choices.map(\.id) }
    return chosen + choices.map(\.id).filter { !chosen.contains($0) }
  }
}

/// Sets tags on rows, from the workspace’s own list.
struct TagsCellEditor: View {
  let cell: EditedCell
  @State private var chosen: [TagID]
  @State private var search: String
  @State private var isShown = false

  init(cell: EditedCell) {
    self.cell = cell
    _chosen = State(initialValue: cell.value.chosenTags)
    _search = State(initialValue: cell.typed ?? "")
  }

  var body: some View {
    CellView(value: chosen.isEmpty ? .empty : .tags(chosen), field: cell.field, lookup: cell.lookup)
      .onAppear { isShown = true }
      .databasePopover(isPresented: $isShown, title: cell.title, closeIdentifier: DatabaseAccessibilityID.cellTagsDone) {
        TagChoiceList(workspace: cell.changes.workspace, search: $search, chosen: chosen, allowsCreating: true, choose: toggle, make: make)
      }
      .onChange(of: isShown) { _, shown in if !shown { cell.exit(.done) } }
      .onChange(of: cell.value) { _, value in chosen = value.chosenTags }
  }

  private func toggle(_ tag: TagID) {
    let isOn = !chosen.contains(tag)
    if isOn { chosen.append(tag) } else { chosen.removeAll { $0 == tag } }
    search = ""
    let rows = cell.rows
    cell.apply { writes in try await writes.setTag(tag, isOn, on: rows) }
  }

  private func make(_ name: String) {
    let (rows, workspace) = (cell.rows, cell.changes.workspace)
    search = ""
    cell.apply { writes in
      let tag = try await TagWrites(workspace).create(name)
      return try await writes.setTag(tag, true, on: rows)
    }
  }
}

struct TagChoiceList: View {
  let workspace: FolioWorkspace
  @Binding var search: String
  let chosen: [TagID]
  var allowsCreating = false
  let choose: (TagID) -> Void
  var make: (String) -> Void = { _ in }
  @State private var tags = ReadObserver<TagList>()

  var body: some View {
    let all = tags.state.value?.items.map(\.tag) ?? []
    ChoiceList(
      prompt: allowsCreating ? Text("Find or create a tag", tableName: "Database") : Text("Find a tag", tableName: "Database"), search: $search,
      items: all.filter { NewChoice.matches($0.name, search) }.map { .init(id: $0.id, name: $0.name, key: RowKey.make($0.id.uuid)) }, chosen: Set(chosen),
      isLoading: tags.state.value == nil, newItem: allowsCreating && tags.state.value != nil ? NewChoice.name(search, among: all.map(\.name)) : nil, choose: choose, make: make
    ) { id in
      if let tag = all.first(where: { $0.id == id }) { ColorChip(title: tag.name, color: tag.color) }
    }
    .task { await tags.run({ workspace.observe([.tag, .pageTag]) { try TagList.load(in: $0) } }) }
  }
}
