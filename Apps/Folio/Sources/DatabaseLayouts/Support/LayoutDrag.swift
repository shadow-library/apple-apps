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
  /// What the rows were last asked for, for `settle(on:)`.
  private var offers: [Offer] = []
  private var count = 0

  private struct Offer {
    let number: Int
    let database: PageID
    let content: Content

    var name: String { "rows.\(number)" }
  }

  /// Starts a drag. The names are what another app gets.
  func begin(_ content: Content, of database: PageID, names: [String]) -> NSItemProvider {
    start(content, of: database)
    let provider = NSItemProvider(object: names.joined(separator: "\n") as NSString)
    provider.registerDataRepresentation(forTypeIdentifier: UTType.folioRows.identifier, visibility: .all) { @Sendable completion in
      completion(Data(), nil)
      return nil
    }
    let offer = Offer(number: number, database: database, content: content)
    offers = offers.suffix(Self.mostOffers - 1) + [offer]
    DragName.put(offer.name, on: provider)
    return provider
  }

  private func start(_ content: Content, of database: PageID) {
    self.database = database
    self.content = content
    count += 1
    number = count
  }

  /// Goes by what the finger holds instead of by the row that was asked last, which on iOS can be another. False when it is no drag that still goes on.
  @discardableResult
  func settle(on names: [String]) -> Bool {
    guard let offer = offers.last(where: { names.contains($0.name) }) else { return false }
    number = offer.number
    database = offer.database
    content = offer.content
    return true
  }

  /// Starts a drag of a row, with the rest of the selection when it is part of one. Other apps get the titles of all of them.
  func begin(_ row: DatabaseRow, from group: RowGroup.Key?, in model: DatabaseModel) -> NSItemProvider {
    let (rows, names) = dragged(with: row, in: model)
    return begin(.rows(rows, from: group), of: model.database, names: names)
  }

  func beginContents(_ row: DatabaseRow, from group: RowGroup.Key?, in model: DatabaseModel) -> [UTType: Data] {
    let (rows, names) = dragged(with: row, in: model)
    start(.rows(rows, from: group), of: model.database)
    return [.folioRows: Data(), .utf8PlainText: Data(names.joined(separator: "\n").utf8)]
  }

  private func dragged(with row: DatabaseRow, in model: DatabaseModel) -> (rows: [PageID], names: [String]) {
    let rows = model.snapshot.map { LayoutActions(model).affected(by: row.id, $0) } ?? [row.id]
    let titles = Dictionary((model.snapshot?.rows ?? []).map { ($0.id, LayoutWords.title(of: $0)) }) { first, _ in first }
    return (rows, rows.compactMap { titles[$0] })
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
    offers = []
  }

  /// More than there are rows on a screen.
  private static let mostOffers = 128
}

/// A drop over a whole layout: the layout says what a point means, and gets the end of it.
struct LayoutDrop: DropDelegate {
  let accepts: () -> Bool
  /// A point in the layout; false where nothing can be dropped.
  let moved: (CGPoint) -> Bool
  let left: () -> Void
  let dropped: (CGPoint) -> Bool

  func validateDrop(info: DropInfo) -> Bool {
    guard info.hasItemsConforming(to: [.folioRows]) else { return false }
    #if os(iOS)
      LayoutDrag.shared.settle(on: DragName.names(in: info.itemProviders(for: [.folioRows])))
    #endif
    return accepts()
  }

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

/// Lets a row of a `List` be dragged: `onDrag` would take the click that selects a row and the second one that opens it.
struct LayoutListRowDrag: ViewModifier {
  let row: DatabaseRow
  let group: RowGroup.Key?
  let model: DatabaseModel

  func body(content: Content) -> some View {
    #if os(macOS)
      content.listRowDrag {
        LayoutDrag.shared.beginContents(row, from: group, in: model)
      } preview: {
        LayoutDragPreview(row: row, model: model)
      }
    #else
      content.itemProvider { LayoutDrag.shared.begin(row, from: group, in: model) }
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
