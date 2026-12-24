import FolioCore
import ShadowDesignSystem
import SwiftUI

/// The name of a group with how many rows it has. A click folds the group away or opens it.
struct LayoutGroupHeading: View {
  let group: RowGroup
  let isFolded: Bool
  let model: DatabaseModel
  let folds: GroupFolds
  let snapshot: DatabaseSnapshot
  let identifier: String

  var body: some View {
    let text = ValueText(shown: snapshot.lookup)
    Button {
      folds.toggle(group, model)
    } label: {
      HStack(spacing: Spacing.space2) {
        Image(systemName: "chevron.right")
          .imageScale(.small)
          .rotationEffect(.degrees(isFolded ? 0 : 90))
          .flipsForRightToLeftLayoutDirection(true)
          .foregroundStyle(ShadowColor.textSecondary)
          .frame(width: Spacing.space4)
        LayoutGroupTitle(group.key, in: snapshot, text)
        Text(group.rows.count, format: .number).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).monospacedDigit()
        Spacer(minLength: 0)
      }
      .frame(minHeight: ShadowDensity.current == .touch ? ShadowMetrics.tapTarget : ShadowMetrics.rowMac)
      .contentShape(Rectangle())
      .shadowAnimation(.fast, value: isFolded)
    }
    .buttonStyle(.plain)
    .contextMenu { menu }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: LayoutWords.title(of: group.key, in: snapshot, text)))
    .accessibilityValue(isFolded ? Text("\(group.rows.count) rows, folded", tableName: "DatabaseLayouts") : Text("\(group.rows.count) rows", tableName: "DatabaseLayouts"))
    .accessibilityAddTraits([.isHeader, .isButton])
    .accessibilityAction { folds.toggle(group, model) }
    .accessibilityIdentifier(identifier)
  }

  @ViewBuilder
  private var menu: some View {
    Button {
      model.addRow(in: group.key)
    } label: {
      Label(title: { Text("New Row", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "plus") })
    }
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.groupNewRow)
    Divider()
    Button {
      folds.set(snapshot.groups, folded: true, model)
    } label: {
      Label(title: { Text("Fold All Groups", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "rectangle.compress.vertical") })
    }
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.groupFoldAll)
    Button {
      folds.set(snapshot.groups, folded: false, model)
    } label: {
      Label(title: { Text("Unfold All Groups", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "rectangle.expand.vertical") })
    }
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.groupUnfoldAll)
  }
}

/// Adds a row where it stands.
struct LayoutAddRowButton: View {
  let identifier: String
  let action: () -> Void
  @State private var isHovering = false

  var body: some View {
    Button(action: action) {
      Label(title: { Text("New Row", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "plus") })
        .shadowFont(.subheadline)
        .foregroundStyle(isHovering ? ShadowColor.textPrimary : ShadowColor.textSecondary)
        .frame(maxWidth: .infinity, minHeight: ShadowDensity.current == .touch ? ShadowMetrics.tapTarget : ShadowMetrics.rowMac, alignment: .leading)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { isHovering = $0 }
    .accessibilityIdentifier(identifier)
  }
}

/// Gives a layout what each of them needs from its window: the Undo command for its changes, and a group for a row that was added without naming one.
struct LayoutUpkeep: ViewModifier {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  var folds: GroupFolds?
  @Environment(\.undoManager) private var undoManager

  func body(content: Content) -> some View {
    content
      .onChange(of: undoManager.map(ObjectIdentifier.init), initial: true) { model.changes.undoManager = undoManager }
      .onChange(of: homeless, initial: true) { _, place in
        guard let place, let group = home(of: place) else { return }
        if isFolded(group) {
          // A column that the board hides cannot be opened for one row, and an edit that shows nowhere would keep the keyboard from the layout.
          guard let folds else {
            model.editing = nil
            return
          }
          folds.toggle(group, model)
        }
        model.editing = CellPlace(row: place.row, field: place.field, group: group.key)
      }
      .onChange(of: snapshot.groups.map(\.isHidden)) { folds?.settle(snapshot.groups) }
  }

  /// The cell being edited, when it is not on screen in the group that the edit names.
  private var homeless: CellPlace? { model.editing.flatMap { home(of: $0) == nil ? nil : $0 } }

  private func home(of place: CellPlace) -> RowGroup? { EditHome.group(for: place, in: snapshot.groups, isFolded: isFolded) }
  private func isFolded(_ group: RowGroup) -> Bool { folds?.isFolded(group) ?? (snapshot.layout == .board && group.isHidden) }
}

nonisolated enum EditHome {
  /// The group that an edit has to go to: the one it names when that is folded, and another that has the row when it names none or one that the row is not in, as a
  /// new row is not when its template or the view's filter gave it another value. Nil where the edit is on screen, or its row nowhere.
  static func group(for place: CellPlace, in groups: [RowGroup], isFolded: (RowGroup) -> Bool) -> RowGroup? {
    let holding = groups.filter { group in group.rows.contains { $0.id == place.row } }
    if let named = holding.first(where: { $0.key == place.group }) { return isFolded(named) ? named : nil }
    return holding.first { !isFolded($0) } ?? holding.first
  }
}
