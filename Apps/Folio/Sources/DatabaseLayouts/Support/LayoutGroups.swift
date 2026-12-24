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
        guard let place, let group = snapshot.groups.first(where: { group in group.rows.contains { $0.id == place.row } }) else { return }
        if folds?.isFolded(group) == true { folds?.toggle(group, model) }
        model.editing = CellPlace(row: place.row, field: place.field, group: group.key)
      }
      .onChange(of: snapshot.groups.map(\.isHidden)) { folds?.settle(snapshot.groups) }
  }

  /// The cell being edited, when its row is on screen in a group that the edit does not name.
  private var homeless: CellPlace? {
    guard let place = model.editing, place.group == nil, !snapshot.groups.isEmpty, snapshot.rows.contains(where: { $0.id == place.row }) else { return nil }
    return place
  }
}
