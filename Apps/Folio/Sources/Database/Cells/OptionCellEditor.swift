import FolioCore
import ShadowDesignSystem
import SwiftUI

/// Chooses the options of a select, a multi-select or a status. The choice shows at once and is written behind it.
struct OptionCellEditor: View {
  let cell: EditedCell
  let property: PropertyID
  let allowsSeveral: Bool
  @State private var chosen: [OptionID]
  @State private var search: String
  @State private var isShown = false

  init(cell: EditedCell, property: PropertyID, allowsSeveral: Bool) {
    self.cell = cell
    self.property = property
    self.allowsSeveral = allowsSeveral
    _chosen = State(initialValue: cell.value.chosenOptions)
    _search = State(initialValue: cell.typed ?? "")
  }

  var body: some View {
    CellView(value: chosen.isEmpty ? .empty : .options(chosen), field: cell.field, lookup: cell.lookup)
      .databasePopover(isPresented: $isShown, title: cell.title, closeIdentifier: DatabaseAccessibilityID.cellOptionsDone) { list }
      .onAppear { isShown = true }
      .onChange(of: isShown) { _, shown in if !shown { cell.exit(.done) } }
      .onChange(of: cell.value) { _, value in chosen = value.chosenOptions }
  }

  private var options: [OptionRecord] { cell.lookup.options(of: property) }
  private var showsDot: Bool { cell.field.form.type == .status }

  private var list: some View {
    ChoiceList(
      prompt: Text("Find or create an option", tableName: "Database"), search: $search,
      items: options.filter { NewChoice.matches($0.name, search) }.map { .init(id: $0.id, name: $0.name, key: RowKey.make($0.id.uuid)) }, chosen: Set(chosen),
      newItem: NewChoice.name(search, among: options.map(\.name)), choose: toggle, make: make
    ) { id in
      if let option = cell.lookup.option(id) { ColorChip(title: option.name, color: option.color, showsDot: showsDot) }
    }
    .safeAreaInset(edge: .bottom) {
      // Several rows that differ show nothing as chosen.
      if !chosen.isEmpty || cell.rows.count > 1 {
        Button {
          clear()
        } label: {
          Text("Clear", tableName: "Database").frame(maxWidth: .infinity)
        }
        .buttonStyle(.shadowPlain)
        .padding(.horizontal, Spacing.space3)
        .padding(.bottom, Spacing.space2)
        .accessibilityIdentifier(DatabaseAccessibilityID.cellClear)
      }
    }
  }

  private func toggle(_ option: OptionID) {
    let wasChosen = chosen.contains(option)
    if allowsSeveral {
      if wasChosen { chosen.removeAll { $0 == option } } else { chosen.append(option) }
      search = ""
    } else {
      chosen = [option]
      isShown = false
      if wasChosen, cell.rows.count == 1 { return }
    }
    let (property, rows, key) = (property, cell.rows, cell.field.key)
    let allowsSeveral = allowsSeveral
    cell.apply { writes in
      if allowsSeveral { return try await writes.setOption(option, !wasChosen, of: property, in: rows) }
      return try await writes.set(.option(option), of: key, in: rows)
    }
  }

  private func make(_ name: String) {
    let (property, rows) = (property, cell.rows)
    search = ""
    cell.apply { writes in try await writes.addOption(OptionDraft(name), to: property, choosingItIn: rows).patch }
    if !allowsSeveral { isShown = false }
  }

  private func clear() {
    chosen = []
    let (rows, key) = (cell.rows, cell.field.key)
    cell.apply { writes in try await writes.set(nil, of: key, in: rows) }
    if !allowsSeveral { isShown = false }
  }
}

nonisolated extension ComputedValue {
  var chosenOptions: [OptionID] { if case .options(let ids) = self { ids } else { [] } }
  var linkedPages: [PageID] { if case .pages(let ids) = self { ids } else { [] } }
  var chosenTags: [TagID] { if case .tags(let ids) = self { ids } else { [] } }
  var heldDate: DateValue? { if case .date(let date) = self { date } else { nil } }
  var heldFiles: [FileReference] { if case .files(let files) = self { files } else { [] } }
}
