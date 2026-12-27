import FolioCore
import ShadowDesignSystem
import SwiftUI

/// A table: cells of rich text under columns the owner sets the width of. One wider than the page scrolls sideways.
struct TableLine: View {
  let context: BlockContext
  let block: BlockModel
  @Binding var hasCaret: Bool
  @State private var available: CGFloat = 0
  @State private var pulled: Pull?
  @State private var isHovered = false
  @State private var caretRow: BlockID?
  @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverRunning
  @Environment(\.accessibilitySwitchControlEnabled) private var isSwitchControlRunning

  struct Pull: Equatable {
    let column: String
    let width: CGFloat
  }

  var body: some View {
    let _ = context.model.structure
    if let grid = context.tree.table(block.id) {
      let widths = widths(of: grid)
      let isActive = context.isEditable && (isAssisted || !block.isSelected && (isHovered || hasCaret))
      let frame = TableFrame(widths: widths, menus: context.isEditable ? TableFrame.menuSide : 0)
      ScrollViewReader { proxy in
        ScrollView(.horizontal) {
          VStack(alignment: .leading, spacing: 0) {
            if context.isEditable { columnMenus(grid, frame, isActive: isActive) }
            rows(grid, frame, isActive: isActive)
            if context.isEditable { addRow(frame).opacity(isActive ? 1 : 0) }
          }
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .background { CaretCellFollower(context: context, table: block.id, proxy: proxy) }
      }
      .padding(.top, context.isEditable ? -TableFrame.overlap.top : 0)
      .padding(.bottom, context.isEditable ? -TableFrame.overlap.bottom : 0)
      .onGeometryChange(for: CGFloat.self, of: \.size.width) { available = $0 }
      .onHover { isHovered = $0 }
      .overlay { if block.isSelected { RoundedRectangle(cornerRadius: Radius.md, style: .continuous).strokeBorder(ShadowColor.accent, lineWidth: 2).allowsHitTesting(false) } }
      .accessibilityElement(children: .contain)
      .accessibilityLabel(Text("Table", tableName: "Blocks"))
      .accessibilityValue(Text(verbatim: Self.extent(of: grid)))
      .accessibilityIdentifier(BlocksAccessibilityID.part(.table, block.id))
    } else {
      UnknownCard(block: block.block, layout: context.layout)
    }
  }

  /// Nothing may wait for a pointer then.
  private var isAssisted: Bool { isVoiceOverRunning || isSwitchControlRunning }

  private func widths(of grid: TableGrid) -> [CGFloat] {
    let free = max(available - (context.isEditable ? TableFrame.menuSide : 0), 0)
    var columns = grid.columns
    if let pulled, let index = columns.firstIndex(where: { $0.id == pulled.column }) { columns[index].width = Int(pulled.width) }
    return TableWidths.widths(of: columns, in: free)
  }

  private func rows(_ grid: TableGrid, _ frame: TableFrame, isActive: Bool) -> some View {
    // Text views are dear, so a large table has them only in the row with the caret.
    let isSmall = grid.rows.count * grid.columns.count <= Self.liveCells
    return LongRows(count: grid.rows.count, held: caretRow.flatMap(grid.rows.firstIndex)) { indices in
      ForEach(indices.map { (index: $0, id: grid.rows[$0]) }, id: \.id) { row($0.id, $0.index, grid, frame, isLive: isSmall || caretRow == $0.id, isActive: isActive) }
    }
    .overlay(alignment: .topLeading) { TableLines(widths: frame.widths) }
    .overlay(alignment: .topLeading) { if context.isEditable { borders(grid, frame) } }
  }

  @ViewBuilder
  private func row(_ id: BlockID, _ index: Int, _ grid: TableGrid, _ frame: TableFrame, isLive: Bool, isActive: Bool) -> some View {
    if let model = context.model.block(id) {
      TableRow(
        context: context, row: model, grid: grid, index: index, frame: frame, hasHeaderRow: block.block.attributes.hasHeaderRow,
        hasHeaderColumn: block.block.attributes.hasHeaderColumn, isLive: isLive, isMenuShown: isAssisted || (isActive && caretRow == id)
      ) { focused in
        if focused {
          caretRow = id
          hasCaret = true
        } else if caretRow == id {
          caretRow = nil
          hasCaret = false
        }
      }
      .equatable()
    }
  }

  private static var liveCells: Int { 60 }

  private static func extent(of grid: TableGrid) -> String {
    [String(localized: "\(grid.rows.count) rows", table: "Blocks"), String(localized: "\(grid.columns.count) columns", table: "Blocks")].formatted(.list(type: .and))
  }

  // Around the cells

  private func columnMenus(_ grid: TableGrid, _ frame: TableFrame, isActive: Bool) -> some View {
    HStack(spacing: 0) {
      ForEach(Array(grid.columns.enumerated()), id: \.element.id) { index, column in
        Menu {
          BlockMenuSections(sections: TableMenu(context: context, table: block.id).column(index, of: grid)).shadowMenuContent()
        } label: {
          Image(systemName: "ellipsis").imageScale(.small).foregroundStyle(ShadowColor.textSecondary)
            .frame(width: min(frame.widths[index], 44), height: TableFrame.strip)
            .contentShape(TableFrame.target)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .frame(width: frame.widths[index])
        .accessibilityLabel(Text("Options for column \(index + 1)", tableName: "Blocks"))
        .accessibilityIdentifier(BlocksAccessibilityID.tableColumn(block.id, column.id))
      }
      Button {
        context.model.activate(context.view)
        context.model.perform { $0.addColumn(to: block.id) }
      } label: {
        Image(systemName: "plus").imageScale(.small).foregroundStyle(ShadowColor.textSecondary).frame(width: frame.menus, height: TableFrame.strip).contentShape(TableFrame.target)
      }
      .buttonStyle(.plain)
      .help(Text("Add Column", tableName: "Blocks"))
      .accessibilityLabel(Text("Add Column", tableName: "Blocks"))
      .accessibilityIdentifier(BlocksAccessibilityID.part(.addColumn, block.id))
    }
    .opacity(isActive ? 1 : 0)
    .allowsHitTesting(isActive || ShadowDensity.current == .touch)
    .shadowAnimation(.fast, value: isActive)
  }

  private func addRow(_ frame: TableFrame) -> some View {
    Button {
      context.model.activate(context.view)
      context.model.perform { $0.addRow(to: block.id) }
    } label: {
      Label {
        Text("Add Row", tableName: "Blocks")
      } icon: {
        Image(systemName: "plus")
      }
      .modifier(QuietControl())
      .padding(.horizontal, Spacing.space2)
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(BlocksAccessibilityID.part(.addRow, block.id))
  }

  /// The edges of the columns, to be pulled.
  private func borders(_ grid: TableGrid, _ frame: TableFrame) -> some View {
    let edges = TableWidths.edges(frame.widths)
    let side: CGFloat = ShadowDensity.current == .touch ? 20 : 8
    return ZStack(alignment: .topLeading) {
      ForEach(Array(grid.columns.enumerated()), id: \.element.id) { index, column in
        if ShadowDensity.current != .touch || hasCaret || pulled?.column == column.id {
          ColumnBorder(
            identifier: BlocksAccessibilityID.columnBorder(block.id, column.id), index: index, width: frame.widths[index], side: side,
            changed: { pulled = Pull(column: column.id, width: CGFloat($0)) }
          ) { width in
            pulled = nil
            context.perform { $0.setWidth(width, ofColumn: column.id, of: block.id) }
          }
          .offset(x: edges[index + 1] - side / 2)
        }
      }
    }
  }
}
