import FolioCore
import ShadowDesignSystem
import SwiftUI

/// A row as a card, on a board and in a gallery: a picture or the first lines of its page, its title, and the properties the view shows.
struct RowCard: View {
  let row: DatabaseRow
  let group: RowGroup.Key?
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  let previews: RowPreviews?
  let pictureHeight: CGFloat
  /// Keeps the place of a picture where a card has none, so that the titles of a gallery stand in line.
  var keepsPicturePlace = false
  let isCursor: Bool
  let choose: () -> Void
  @State private var isHovering = false

  private var isEditing: Bool { model.editing.map { $0.row == row.id && $0.field == .title && ($0.group == nil || group == nil || $0.group == group) } ?? false }
  private var isSelected: Bool { model.selection.contains(row.id) }
  private var actions: LayoutActions { LayoutActions(model) }

  var body: some View {
    let fields = snapshot.cardFields(of: row).filter { $0.key != snapshot.grouping?.field }
    VStack(alignment: .leading, spacing: 0) {
      header
      VStack(alignment: .leading, spacing: Spacing.space2) {
        title
        if !fields.isEmpty { CardFields(row: row, fields: fields, lookup: snapshot.lookup) }
      }
      .padding(Spacing.space3)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .background(isHovering ? ShadowColor.bgHover : ShadowColor.surfaceCard)
    .clipShape(shape)
    .overlay { shape.strokeBorder(border, lineWidth: isCursor || isSelected ? 2 : 1) }
    .overlay(alignment: .topTrailing) {
      if isSelected || !model.selection.isEmpty { SelectionMark(isSelected: isSelected).padding(Spacing.space2) }
    }
    .contentShape(shape)
    .onTapGesture { tap() }
    .onHover { isHovering = $0 }
    .contextMenu { LayoutRowMenu(row: row.id, group: group, model: model).shadowMenuContent() }
    .accessibilityElement(children: isEditing ? .contain : .ignore)
    .accessibilityLabel(Text(verbatim: LayoutWords.title(of: row)))
    .accessibilityValue(Text(verbatim: RowSpeech.text(row, fields, ValueText(shown: snapshot.lookup))))
    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction { model.open(row.id) }
    .modifier(RowMoveActions(row: row.id, group: group, model: model))
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.card(row.id))
  }

  private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous) }

  private var border: Color {
    if isCursor { return ShadowColor.focusRing }
    return isSelected ? ShadowColor.accent : ShadowColor.borderDefault
  }

  @ViewBuilder
  private var header: some View {
    if let picture = snapshot.picture(of: row, previews: previews) {
      CardPictureView(picture: picture, height: pictureHeight, fits: snapshot.view.options.fitsPictures)
    } else if snapshot.view.options.preview == .content, let lines = previews?[row.id]?.lines, !lines.isEmpty {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        ForEach(lines.indices, id: \.self) { index in Text(verbatim: lines[index]).lineLimit(2) }
      }
      .shadowFont(.footnote)
      .foregroundStyle(ShadowColor.textSecondary)
      .padding(Spacing.space3)
      .frame(maxWidth: .infinity, alignment: .topLeading)
      .frame(height: pictureHeight, alignment: .top)
      .clipped()
      .background(ShadowColor.surfaceWell)
    } else if keepsPicturePlace {
      ShadowColor.surfaceWell
        .frame(height: pictureHeight)
        .overlay { if let icon = row.icon { PageIconView(icon: icon, variant: .page, side: 36) } }
    }
  }

  @ViewBuilder
  private var title: some View {
    if isEditing {
      LayoutTitleEditor(row: row, model: model, snapshot: snapshot)
    } else {
      LayoutRowTitle(row: row, style: .headline, lines: 3)
    }
  }

  private func tap() {
    guard !isEditing else { return }
    // The keyboard goes on from the card that was clicked; a finger leaves no mark.
    if ShadowDensity.current == .compact { choose() }
    actions.tap(row.id, extending: PointerModifiers.isExtending)
  }
}

/// Edits the title of a row where it stands, as after adding one.
struct LayoutTitleEditor: View {
  let row: DatabaseRow
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot

  var body: some View {
    if let field = snapshot.field(.title) {
      CellEditor(rows: [row.id], field: field, value: row[.title], lookup: snapshot.lookup, changes: model.changes) { _ in model.editing = nil }
    }
  }
}

/// What a card says under its title, one property on each line. Values explain themselves on a card, and the pointer tells which property it is.
struct CardFields: View {
  let row: DatabaseRow
  let fields: [DatabaseField]
  let lookup: DatabaseLookup

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      ForEach(fields) { field in
        CellView(value: row[field.key], field: field, lookup: lookup, style: .card).help(Text(verbatim: LayoutWords.name(of: field)))
      }
    }
  }
}

/// The moves of a drag as actions for VoiceOver.
struct RowMoveActions: ViewModifier {
  let row: PageID
  let group: RowGroup.Key?
  let model: DatabaseModel

  func body(content: Content) -> some View {
    let actions = LayoutActions(model)
    content.accessibilityActions {
      if actions.canArrange {
        Button {
          if let spot = siblings?.up([row]) { model.move([row], to: spot) }
        } label: {
          Text("Move Up", tableName: "DatabaseLayouts")
        }
        Button {
          if let spot = siblings?.down([row]) { model.move([row], to: spot) }
        } label: {
          Text("Move Down", tableName: "DatabaseLayouts")
        }
      }
      if let snapshot = model.snapshot, let group, actions.canChangeGroup(snapshot), let index = snapshot.groups.firstIndex(where: { $0.key == group }) {
        let text = ValueText(shown: snapshot.lookup)
        ForEach([index - 1, index + 1].filter(snapshot.groups.indices.contains), id: \.self) { other in
          let target = snapshot.groups[other].key
          Button {
            model.move([row], from: group, to: target)
          } label: {
            Text("Move to \(LayoutWords.title(of: target, in: snapshot, text))", tableName: "DatabaseLayouts")
          }
        }
      }
      Button {
        actions.toggle(row)
      } label: {
        Text("Select", tableName: "DatabaseLayouts")
      }
    }
  }

  private var siblings: RowSiblings? { model.snapshot.map { RowSiblings($0, group: group) } }
}

/// What is held down while the pointer clicks. Fingers hold nothing.
enum PointerModifiers {
  /// Command adds one more, as in any list.
  static var isExtending: Bool {
    #if os(macOS)
      NSEvent.modifierFlags.contains(.command)
    #else
      false
    #endif
  }

  static var isShifted: Bool {
    #if os(macOS)
      NSEvent.modifierFlags.contains(.shift)
    #else
      false
    #endif
  }
}
