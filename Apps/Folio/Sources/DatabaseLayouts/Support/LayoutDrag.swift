import FolioCore
import Foundation
import ShadowDesignSystem
import SwiftUI
import UniformTypeIdentifiers

nonisolated extension UTType {
  /// Marks a drag as rows of a database. What is dragged stays in `LayoutDrag`; other apps get the rows’ titles as text.
  static let folioRows = UTType(exportedAs: "com.shadow.apps.folio.rows")
}

/// What is being dragged between or within the layouts. A drop has to say where it would land long before the system hands over what it carries, so the drag keeps it.
@MainActor
final class LayoutDrag {
  static let shared = LayoutDrag()

  enum Content: Equatable {
    /// The group they were taken from; a row that is in several leaves only that one.
    case rows([PageID], from: RowGroup.Key?)
    /// A column of a board.
    case group(RowGroup.Key)
  }

  private(set) var database: PageID?
  private(set) var content: Content?
  /// Tells one drag from the next, for a layout that remembers where the pointer came in.
  private(set) var number = 0

  /// Starts a drag. The names are what another app gets.
  func begin(_ content: Content, of database: PageID, names: [String]) -> NSItemProvider {
    self.database = database
    self.content = content
    number += 1
    let provider = NSItemProvider(object: names.joined(separator: "\n") as NSString)
    provider.registerDataRepresentation(forTypeIdentifier: UTType.folioRows.identifier, visibility: .all) { @Sendable completion in
      completion(Data(), nil)
      return nil
    }
    return provider
  }

  /// Starts a drag of a row, with the rest of the selection when it is part of one. Other apps get the titles of all of them unless some are `named`.
  func begin(_ row: DatabaseRow, from group: RowGroup.Key?, in model: DatabaseModel, named: [PageID]? = nil) -> NSItemProvider {
    let rows = model.snapshot.map { LayoutActions(model).affected(by: row.id, $0) } ?? [row.id]
    let titles = Dictionary((model.snapshot?.rows ?? []).map { ($0.id, LayoutWords.title(of: $0)) }) { first, _ in first }
    return begin(.rows(rows, from: group), of: model.database, names: (named ?? rows).compactMap { titles[$0] })
  }

  func rows(in database: PageID) -> (rows: [PageID], source: RowGroup.Key?)? {
    guard self.database == database, case .rows(let rows, let source) = content else { return nil }
    return (rows, source)
  }

  func group(in database: PageID) -> RowGroup.Key? {
    guard self.database == database, case .group(let key) = content else { return nil }
    return key
  }

  func end() {
    database = nil
    content = nil
  }
}

/// A drop over a whole layout: the layout says what a point means, and gets the end of it.
struct LayoutDrop: DropDelegate {
  let accepts: () -> Bool
  /// A point in the layout; false where nothing can be dropped.
  let moved: (CGPoint) -> Bool
  let left: () -> Void
  let dropped: (CGPoint) -> Bool

  func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.folioRows]) && accepts() }

  func dropEntered(info: DropInfo) { _ = moved(info.location) }

  func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: moved(info.location) ? .move : .cancel) }

  func dropExited(info: DropInfo) { left() }

  func performDrop(info: DropInfo) -> Bool {
    let done = dropped(info.location)
    left()
    LayoutDrag.shared.end()
    return done
  }
}

/// Lets a row be dragged, with the rest of the selection when it is part of one.
struct LayoutRowDrag: ViewModifier {
  let row: DatabaseRow
  let group: RowGroup.Key?
  let model: DatabaseModel

  func body(content: Content) -> some View {
    content.onDrag {
      LayoutDrag.shared.begin(row, from: group, in: model)
    } preview: {
      LayoutDragPreview(row: row, model: model)
    }
  }
}

/// Lets a row of a `List` be dragged. On the Mac the list drags it by itself: `onDrag` would take the click that selects a row and the second one that opens it. The
/// list asks each row that is dragged for what it carries, so there a row names only itself.
struct LayoutListRowDrag: ViewModifier {
  let row: DatabaseRow
  let group: RowGroup.Key?
  let model: DatabaseModel

  func body(content: Content) -> some View {
    #if os(macOS)
      content.itemProvider { LayoutDrag.shared.begin(row, from: group, in: model, named: [row.id]) }
    #else
      content.modifier(LayoutRowDrag(row: row, group: group, model: model))
    #endif
  }
}

/// What is under the pointer while rows are dragged: the one that was taken, and how many come with it.
struct LayoutDragPreview: View {
  let row: DatabaseRow
  let model: DatabaseModel

  var body: some View {
    let count = model.selection.contains(row.id) ? model.selection.count : 1
    HStack(spacing: Spacing.space2) {
      LayoutRowTitle(row: row)
      if count > 1 {
        Text(count, format: .number)
          .shadowFont(.caption)
          .foregroundStyle(ShadowColor.onAccent)
          .padding(.horizontal, Spacing.space2)
          .padding(.vertical, Spacing.space05)
          .background(ShadowColor.accent, in: Capsule())
      }
    }
    .padding(.horizontal, Spacing.space3)
    .padding(.vertical, Spacing.space2)
    .frame(maxWidth: 280)
    .background(ShadowColor.surfaceRaised, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
    .contentShape(.dragPreview, RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
  }
}
