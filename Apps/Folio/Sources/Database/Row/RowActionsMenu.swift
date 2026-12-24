import FolioCore
import ShadowDesignSystem
import SwiftUI

/// What can be done with rows: open, copy, duplicate, move, delete. The same in every layout's context menu.
struct RowActionsMenu: View {
  let rows: [PageID]
  let model: DatabaseModel
  @Environment(\.openWindow) private var openWindow
  @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows

  var body: some View {
    if rows.count == 1, let row = rows.first {
      item(Text("Open", tableName: "Database"), "arrow.up.forward.square", DatabaseAccessibilityID.rowOpen) { model.open(row) }
      if supportsMultipleWindows {
        item(Text("Open in New Window", tableName: "Database"), "macwindow.badge.plus", DatabaseAccessibilityID.rowOpenWindow) {
          openWindow(id: FolioApp.pageWindow, value: FolioPlace.page(row))
        }
      }
    }
    item(Text("Copy", tableName: "Database"), "doc.on.doc", DatabaseAccessibilityID.rowCopy) { model.copy(rows) }
    item(Text("Duplicate", tableName: "Database"), "plus.square.on.square", DatabaseAccessibilityID.rowDuplicate) { model.duplicate(rows) }
    item(Text("Move to…", tableName: "Database"), "arrow.right.doc.on.clipboard", DatabaseAccessibilityID.rowMove) { model.window.navigator.sheet = .move(rows) }
    item(Text("Export…", tableName: "Database"), "square.and.arrow.up", DatabaseAccessibilityID.rowExport) { model.window.navigator.sheet = .export(.pages(rows)) }
    Divider()
    Button(role: .destructive) {
      model.trash(rows)
    } label: {
      Label(title: { Text("Move to Trash", tableName: "Database") }, icon: { Image(systemName: "trash") })
    }
    .accessibilityIdentifier(DatabaseAccessibilityID.rowTrash)
  }

  private func item(_ title: Text, _ symbol: String, _ identifier: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) { Label(title: { title }, icon: { Image(systemName: symbol) }) }.accessibilityIdentifier(identifier)
  }
}

/// What can be done with the rows that are selected. A value chosen here goes into every one of them.
struct SelectionBar: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  @State private var field: FieldKey?
  @Environment(\.horizontalSizeClass) private var sizeClass

  var body: some View {
    let rows = model.ordered(model.selection)
    VStack(alignment: .leading, spacing: Spacing.space1) {
      if let field, let editable = snapshot.field(field) { setting(editable, rows) }
      HStack(spacing: Spacing.space1) {
        Text("\(rows.count) selected", tableName: "Database").fontWeight(.medium).lineLimit(1).layoutPriority(1)
        Spacer(minLength: Spacing.space2)
        setMenu
        if sizeClass != .compact {
          button(Text("Duplicate", tableName: "Database"), "plus.square.on.square", DatabaseAccessibilityID.selectionDuplicate) { model.duplicate(rows) }
          button(Text("Move to…", tableName: "Database"), "arrow.right.doc.on.clipboard", DatabaseAccessibilityID.selectionMove) { model.window.navigator.sheet = .move(rows) }
          button(Text("Export…", tableName: "Database"), "square.and.arrow.up", DatabaseAccessibilityID.selectionExport) {
            model.window.navigator.sheet = .export(.pages(rows))
          }
        }
        button(Text("Move to Trash", tableName: "Database"), "trash", DatabaseAccessibilityID.selectionTrash) { model.trash(rows) }
        more(rows)
        button(Text("Deselect All", tableName: "Database"), "xmark", DatabaseAccessibilityID.selectionClear) { model.selection = [] }
      }
    }
    .foregroundStyle(ShadowColor.textPrimary)
    .padding(.horizontal, Spacing.space4)
    .padding(.vertical, Spacing.space1)
    .frame(maxWidth: 640)
    .shadowGlass(in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
    .padding(.horizontal, Spacing.space3)
    .padding(.bottom, Spacing.space2)
    .frame(maxWidth: .infinity)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(DatabaseAccessibilityID.selection)
    .onChange(of: field) { if field == nil { model.query.hidden = nil } }
    .onDisappear { model.query.hidden = nil }
  }

  private var setMenu: some View {
    Menu {
      ForEach(snapshot.fields.filter { $0.isEditable && $0.key != .title }) { choice in
        Button {
          field = choice.key
        } label: {
          Label(title: { Text(verbatim: DatabaseWords.name(of: choice)) }, icon: { Image(systemName: DatabaseWords.symbol(of: choice.form)) })
        }
        .accessibilityIdentifier(DatabaseAccessibilityID.selectionField(RowKey.make(choice.key.text)))
      }
    } label: {
      Label(title: { Text("Set Value", tableName: "Database") }, icon: { Image(systemName: "square.and.pencil") })
        .labelStyle(.titleAndIcon)
        .lineLimit(1)
        .frame(minHeight: IconButton.side)
        .contentShape(Rectangle())
    }
    .databaseMenu()
    .accessibilityIdentifier(DatabaseAccessibilityID.selectionSet)
  }

  private func more(_ rows: [PageID]) -> some View {
    Menu {
      Button {
        model.selectAll()
      } label: {
        Label(title: { Text("Select All", tableName: "Database") }, icon: { Image(systemName: "checkmark.circle") })
      }
      .accessibilityIdentifier(DatabaseAccessibilityID.selectionAll)
      Button {
        model.copy(rows)
      } label: {
        Label(title: { Text("Copy", tableName: "Database") }, icon: { Image(systemName: "doc.on.doc") })
      }
      .accessibilityIdentifier(DatabaseAccessibilityID.selectionCopy)
      if sizeClass == .compact {
        Button {
          model.duplicate(rows)
        } label: {
          Label(title: { Text("Duplicate", tableName: "Database") }, icon: { Image(systemName: "plus.square.on.square") })
        }
        .accessibilityIdentifier(DatabaseAccessibilityID.selectionDuplicate)
        Button {
          model.window.navigator.sheet = .move(rows)
        } label: {
          Label(title: { Text("Move to…", tableName: "Database") }, icon: { Image(systemName: "arrow.right.doc.on.clipboard") })
        }
        .accessibilityIdentifier(DatabaseAccessibilityID.selectionMove)
        Button {
          model.window.navigator.sheet = .export(.pages(rows))
        } label: {
          Label(title: { Text("Export…", tableName: "Database") }, icon: { Image(systemName: "square.and.arrow.up") })
        }
        .accessibilityIdentifier(DatabaseAccessibilityID.selectionExport)
      }
    } label: {
      DatabaseMoreLabel(title: Text("More", tableName: "Database"))
    }
    .databaseMenu()
    .accessibilityIdentifier(DatabaseAccessibilityID.selectionMore)
  }

  private func button(_ title: Text, _ symbol: String, _ identifier: String, _ action: @escaping () -> Void) -> some View {
    IconButton(title: title, systemImage: symbol, identifier: identifier, action: action)
  }

  private func setting(_ field: DatabaseField, _ rows: [PageID]) -> some View {
    HStack(spacing: Spacing.space2) {
      Text(verbatim: DatabaseWords.name(of: field)).foregroundStyle(ShadowColor.textSecondary).lineLimit(1)
      if snapshot.rows.first?.holds(field.key) == true {
        CellEditor(rows: rows, field: field, value: common(field.key, rows), lookup: snapshot.lookup, changes: model.changes) { _ in self.field = nil }
          .id(field.key)
          .padding(.horizontal, Spacing.space2)
          .frame(minHeight: IconButton.side)
          .background(ShadowColor.surfaceWell, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
      } else {
        // The view hides the property, so its values are loaded first. They would all pass for empty.
        ProgressView()
          .controlSize(.small)
          .frame(maxWidth: .infinity, minHeight: IconButton.side, alignment: .leading)
          .task(id: field.key) { model.query.hidden = field.key }
      }
      IconButton(title: Text("Cancel", tableName: "Database"), systemImage: "xmark", identifier: DatabaseAccessibilityID.selectionCancel) { self.field = nil }
    }
  }

  /// What the rows share, to start from; rows that differ start from nothing.
  private func common(_ field: FieldKey, _ rows: [PageID]) -> ComputedValue {
    let chosen = Set(rows)
    let values = snapshot.rows.lazy.filter { chosen.contains($0.id) }.map { $0[field] }
    guard let first = values.first, values.allSatisfy({ $0 == first }) else { return .empty }
    return first
  }
}
