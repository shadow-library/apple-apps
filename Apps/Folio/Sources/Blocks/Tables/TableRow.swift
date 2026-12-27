import FolioCore
import ShadowDesignSystem
import SwiftUI

/// The widths a table's rows and the menus around them share.
nonisolated struct TableFrame: Equatable {
  let widths: [CGFloat]
  /// The strip at the end of the rows for their menus.
  let menus: CGFloat

  @MainActor static var strip: CGFloat { ShadowDensity.current == .touch ? 32 : 24 }
  /// The controls above and below a table show only under the pointer on the Mac, so they reach into the room between the blocks instead of adding to it.
  @MainActor static var overlap: (top: CGFloat, bottom: CGFloat) { ShadowDensity.current == .touch ? (0, 0) : (12, 16) }
  @MainActor static var menuSide: CGFloat { ShadowDensity.current == .touch ? 32 : 24 }
  /// As large as a finger needs, over the edges of what is seen.
  @MainActor static var target: some Shape { Rectangle().inset(by: ShadowDensity.current == .touch ? -6 : 0) }
}

struct TableRow: View, Equatable {
  let context: BlockContext
  let row: BlockModel
  let grid: TableGrid
  let index: Int
  let frame: TableFrame
  let hasHeaderRow: Bool
  let hasHeaderColumn: Bool
  /// Whether its cells can be typed into at once; else a click on one makes them so.
  let isLive: Bool
  let isMenuShown: Bool
  let focused: (Bool) -> Void
  @State private var isHovered = false

  nonisolated static func == (a: TableRow, b: TableRow) -> Bool {
    a.row === b.row && a.index == b.index && a.frame == b.frame && a.grid == b.grid && a.hasHeaderRow == b.hasHeaderRow && a.hasHeaderColumn == b.hasHeaderColumn
      && a.isLive == b.isLive && a.isMenuShown == b.isMenuShown && a.context.view == b.context.view && a.context.layout == b.context.layout
  }

  var body: some View {
    HStack(alignment: .top, spacing: 0) {
      ForEach(Array(zip(grid.columns, frame.widths).enumerated()), id: \.element.0.id) { column, item in
        cell(item.0.id, column).frame(width: item.1, alignment: .leading).id(CellPlaceKey(row: row.id, column: item.0.id))
      }
      if context.isEditable { menu.opacity(isMenuShown || isHovered ? 1 : 0) }
    }
    // Every cell is as tall as the tallest, so that all of it can be clicked.
    .fixedSize(horizontal: false, vertical: true)
    .background(alignment: .leading) { if isHeaderRow { ShadowColor.surfaceWell.frame(width: frame.widths.reduce(0, +)) } }
    .overlay(alignment: .bottomLeading) { if index < grid.rows.count - 1 { ShadowColor.borderSubtle.frame(width: frame.widths.reduce(0, +), height: 1) } }
    .contentShape(Rectangle())
    .onHover { isHovered = $0 }
  }

  private var isHeaderRow: Bool { hasHeaderRow && index == 0 }

  private func cell(_ column: String, _ number: Int) -> some View {
    let place = TextPlace.cell(row.id, column: column)
    let isHeader = isHeaderRow || (hasHeaderColumn && number == 0)
    let style = context.style(of: row.block, at: place, isHeader: isHeader)
    let label = Text("Row \(index + 1), column \(number + 1)", tableName: "Blocks")
    return Group {
      if isLive || row.caret?.place == place {
        BlockWords(context: context, block: row, place: place, style: style, label: label, focused: focused)
      } else {
        let words = row.block.attributes.cells[column] ?? .empty
        BlockTextLabel(text: words, style: style)
          .frame(maxWidth: .infinity, minHeight: Self.lineHeight, alignment: .leading)
          .accessibilityElement(children: .combine)
          .accessibilityLabel(label)
          .accessibilityValue(Text(verbatim: words.plain))
          .accessibilityAddTraits(context.isEditable ? .isButton : [])
          .accessibilityAction { enter(place) }
          .accessibilityIdentifier(BlocksAccessibilityID.text(place))
      }
    }
    .padding(.horizontal, Spacing.space2)
    .padding(.vertical, ShadowDensity.current == .touch ? 10 : 6)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background { if hasHeaderColumn, number == 0, !isHeaderRow { ShadowColor.surfaceWell } }
    .contentShape(Rectangle())
    .onTapGesture { enter(place) }
  }

  private func enter(_ place: TextPlace) {
    guard context.isEditable else { return }
    context.model.select(.text(TextSelection(place, caret: row.block.text(at: place).length)), in: context.view)
  }

  private var menu: some View {
    Menu {
      BlockMenuSections(sections: TableMenu(context: context, table: grid.table).row(index, of: grid)).shadowMenuContent()
    } label: {
      Image(systemName: "ellipsis").imageScale(.small).foregroundStyle(ShadowColor.textSecondary).frame(width: frame.menus, height: TableFrame.menuSide).contentShape(
        TableFrame.target)
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .accessibilityLabel(Text("Options for row \(index + 1)", tableName: "Blocks"))
    .accessibilityIdentifier(BlocksAccessibilityID.tableRow(row.id))
  }

  private static let lineHeight: CGFloat = 20
}

/// The rows of a table in stretches, of which only the ones near the screen are laid out, since hundreds of cells are dear.
struct LongRows<Rows: View>: View {
  let count: Int
  /// The row with the caret, whose text view must not go.
  var held: Int?
  @ViewBuilder let rows: (Range<Int>) -> Rows

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(Array(stride(from: 0, to: count, by: Self.stretch)), id: \.self) { start in
        let indices = start..<min(start + Self.stretch, count)
        RowStretch(count: indices.count, isHeld: count <= Self.few || start == 0 || held.map(indices.contains) ?? false) { rows(indices) }
      }
    }
  }

  private static var stretch: Int { 10 }
  private static var few: Int { 30 }
}

/// Some rows of a long table. Far from what is on screen they only keep their place.
private struct RowStretch<Rows: View>: View {
  private static var usualRow: CGFloat { ShadowDensity.current == .touch ? 42 : 32 }

  let count: Int
  let isHeld: Bool
  @ViewBuilder let rows: Rows
  @State private var isNear = false
  @State private var height: CGFloat?

  init(count: Int, isHeld: Bool, @ViewBuilder rows: () -> Rows) {
    self.count = count
    self.isHeld = isHeld
    self.rows = rows()
  }

  var body: some View {
    Group {
      if isNear || isHeld {
        VStack(alignment: .leading, spacing: 0) { rows }.onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
      } else {
        Color.clear.frame(width: 1, height: height ?? CGFloat(count) * Self.usualRow)
      }
    }
    .onGeometryChange(for: Bool.self, of: RowNearness.isNear) { isNear = $0 }
  }
}

private nonisolated enum RowNearness {
  /// Less than a screen away.
  static func isNear(_ place: GeometryProxy) -> Bool {
    guard let seen = place.bounds(of: .scrollView(axis: .vertical)) else { return true }
    return seen.maxY + seen.height > 0 && seen.minY - seen.height < place.size.height
  }
}

nonisolated struct CellPlaceKey: Hashable {
  let row: BlockID
  let column: String
}

/// The frame of a table and the lines between its columns.
struct TableLines: View {
  let widths: [CGFloat]

  var body: some View {
    let edges = TableWidths.edges(widths)
    ZStack(alignment: .topLeading) {
      ForEach(Array(edges.dropFirst().dropLast().enumerated()), id: \.offset) { _, x in
        ShadowColor.borderSubtle.frame(width: 1).frame(maxHeight: .infinity).offset(x: x - 0.5)
      }
      RoundedRectangle(cornerRadius: Radius.md, style: .continuous).strokeBorder(ShadowColor.borderDefault)
    }
    .frame(width: edges.last ?? 0)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

/// The edge between two columns: pulling it sets the width of the one before it.
struct ColumnBorder: View {
  let identifier: String
  let index: Int
  let width: CGFloat
  let side: CGFloat
  let changed: (Int) -> Void
  let ended: (Int) -> Void
  @Environment(\.layoutDirection) private var direction
  @State private var start: CGFloat?
  @State private var isHovered = false

  init(identifier: String, index: Int, width: CGFloat, side: CGFloat, changed: @escaping (Int) -> Void, ended: @escaping (Int) -> Void) {
    self.identifier = identifier
    self.index = index
    self.width = width
    self.side = side
    self.changed = changed
    self.ended = ended
  }

  var body: some View {
    Rectangle().fill(isHovered || start != nil ? ShadowColor.accent : .clear).frame(width: 2)
      .frame(width: side)
      .frame(maxHeight: .infinity)
      .contentShape(Rectangle())
      .onHover { isHovered = $0 }
      .resizePointer()
      .highPriorityGesture(
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
          .onChanged { drag in
            let from = start ?? width
            start = from
            changed(TableWidths.resized(from, by: distance(drag)))
          }
          .onEnded { drag in
            ended(TableWidths.resized(start ?? width, by: distance(drag)))
            start = nil
          }
      )
      .accessibilityElement()
      .accessibilityLabel(Text("Width of column \(index + 1)", tableName: "Blocks"))
      .accessibilityValue(Text(verbatim: Double(width).formatted(.number.precision(.fractionLength(0)))))
      .accessibilityAdjustableAction { step in ended(TableWidths.resized(width, by: step == .increment ? 20 : -20)) }
      .accessibilityIdentifier(identifier)
  }

  private func distance(_ drag: DragGesture.Value) -> CGFloat { direction == .rightToLeft ? -drag.translation.width : drag.translation.width }
}

extension View {
  /// The pointer that says something can be pulled sideways.
  @ViewBuilder
  func resizePointer() -> some View {
    #if os(macOS)
      pointerStyle(.columnResize)
    #else
      self
    #endif
  }
}

/// Keeps the cell with the caret in view as Tab and the arrows move it through a wide table.
struct CaretCellFollower: View {
  let context: BlockContext
  let table: BlockID
  let proxy: ScrollViewProxy

  var body: some View {
    Color.clear.accessibilityHidden(true)
      .onChange(of: context.model.selection) { old, new in
        guard context.model.activeView == context.view, case .text(let caret) = new, case .cell(let row, let column) = caret.place, context.tree.parent(of: row) == table else {
          return
        }
        if case .text(let before) = old, before.place == caret.place { return }
        proxy.scrollTo(CellPlaceKey(row: row, column: column))
      }
  }
}
