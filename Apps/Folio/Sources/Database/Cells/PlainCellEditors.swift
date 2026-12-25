import FolioCore
import ShadowDesignSystem
import SwiftUI

/// Sets a date. It is written once, when the panel closes, so that trying days out leaves one step to undo.
struct DateCellEditor: View {
  let cell: EditedCell
  @State private var draft: EditDraft<DateValue?>
  @State private var isShown = false
  @State private var isCleared = false
  @State private var isKept = false
  @Environment(FolioServices.self) private var services

  init(cell: EditedCell) {
    self.cell = cell
    _draft = State(initialValue: EditDraft(cell.value.heldDate, typed: cell.typed.flatMap { CellConversion.date(in: $0) }.map(Optional.some)))
  }

  private var date: DateValue? { draft.value }

  var body: some View {
    CellView(value: date.map { .date($0) } ?? .empty, field: cell.field, lookup: cell.lookup)
      .onAppear { isShown = true }
      .databasePopover(isPresented: $isShown, title: cell.title, closeIdentifier: DatabaseAccessibilityID.cellDateDone) {
        ScrollView { DateValueEditor(value: edited, today: services.day.today, clear: clear).padding(Spacing.space4) }.scrollBounceBehavior(.basedOnSize)
      }
      .onChange(of: cell.value) { _, value in draft.follow(value.heldDate) }
      .onChange(of: isShown) { _, shown in
        guard !shown else { return }
        keep()
        cell.exit(.done)
      }
      .onDisappear(perform: keep)
      .savesBeforeStopping {
        guard !isKept, draft.isChanged else { return }
        save()
        draft = EditDraft(date)
      }
  }

  /// The first day chosen in a property that asks for times starts at nine.
  private var edited: Binding<DateValue?> {
    Binding {
      date
    } set: { new in
      guard date == nil, let first = new, !first.hasTime, cell.field.config.includesTime else {
        draft.value = new
        return
      }
      draft.value = DateValue(first.start, minute: 9 * 60, end: first.end, endMinute: first.end == nil ? nil : 10 * 60)
    }
  }

  /// Several rows may have dates that differ, where the editor shows none.
  private var clear: (() -> Void)? {
    guard cell.rows.count > 1 else { return nil }
    return {
      draft.value = nil
      isCleared = true
      isShown = false
    }
  }

  private func keep() {
    guard !isKept, draft.isChanged || isCleared else { return }
    isKept = true
    save()
  }

  private func save() {
    let (rows, key, date) = (cell.rows, cell.field.key, date)
    cell.apply { writes in try await writes.set(date.map { .date($0) }, of: key, in: rows) }
  }
}

/// A click flips one box at once. Several rows are asked, since they may differ.
struct CheckCellEditor: View {
  let cell: EditedCell
  @State private var isShown = false
  @State private var isDone = false

  var body: some View {
    let isOn = cell.value == .flag(true)
    CellView(value: .flag(cell.rows.count == 1 ? isOn != isDone : isOn), field: cell.field, lookup: cell.lookup)
      .databasePopover(isPresented: $isShown, title: cell.title, closeIdentifier: DatabaseAccessibilityID.cellCheckDone, width: 220) {
        VStack(spacing: Spacing.space2) {
          choice(true, Text("Check", tableName: "Database"), "checkmark.square.fill", DatabaseAccessibilityID.cellCheck)
          choice(false, Text("Uncheck", tableName: "Database"), "square", DatabaseAccessibilityID.cellUncheck)
        }
        .padding(Spacing.space3)
      }
      .onAppear {
        guard !isDone else { return }
        guard cell.rows.count == 1 else {
          isShown = true
          return
        }
        isDone = true
        set(!isOn)
        cell.exit(.done)
      }
      .onChange(of: isShown) { _, shown in if !shown { cell.exit(.done) } }
  }

  private func choice(_ isOn: Bool, _ title: Text, _ symbol: String, _ identifier: String) -> some View {
    Button {
      set(isOn)
      isShown = false
    } label: {
      Label(title: { title }, icon: { Image(systemName: symbol) }).frame(maxWidth: .infinity)
    }
    .buttonStyle(.shadowBordered)
    .accessibilityIdentifier(identifier)
  }

  private func set(_ isOn: Bool) {
    let (rows, key) = (cell.rows, cell.field.key)
    cell.apply { writes in try await writes.set(.checkbox(isOn), of: key, in: rows) }
  }
}
