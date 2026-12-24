import FolioCore
import ShadowDesignSystem
import SwiftUI

/// Columns side by side where there is room, below each other where there is not. The space between two is pulled to share the width differently.
struct ColumnsLine: View {
  let context: BlockContext
  let block: BlockModel
  @State private var available: CGFloat = 0
  @State private var pulled: [Int]?

  var body: some View {
    let _ = context.model.structure
    let columns = block.block.type == .column ? [block.id] : context.tree.columns(of: block.id)
    let shares = pulled ?? ColumnShares.shares(of: block.id, in: context.tree)
    let free = available - BlockMeasure.columnGap * CGFloat(max(columns.count - 1, 0))
    Group {
      if columns.count < 2 || context.isCompact || free / CGFloat(columns.count) < BlockMeasure.narrowestColumn {
        VStack(alignment: .leading, spacing: Spacing.space4) { ForEach(columns, id: \.self) { column($0) } }
      } else {
        HStack(alignment: .top, spacing: 0) {
          ForEach(Array(columns.enumerated()), id: \.element) { index, id in
            if index > 0 { divider(after: columns[index - 1], index - 1, free) }
            column(id).frame(width: max(free * CGFloat(shares.indices.contains(index) ? shares[index] : 0) / CGFloat(ColumnShares.whole), 1), alignment: .topLeading)
          }
        }
        // The lines between them are as tall as the tallest one.
        .fixedSize(horizontal: false, vertical: true)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .onGeometryChange(for: CGFloat.self, of: \.size.width) { available = $0 }
    .overlay { if block.isSelected { RoundedRectangle(cornerRadius: Radius.md, style: .continuous).strokeBorder(ShadowColor.accent, lineWidth: 2).allowsHitTesting(false) } }
    .accessibilityElement(children: .contain)
  }

  private func column(_ id: BlockID) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      let rows = context.model.rows(in: id)
      if rows.isEmpty {
        InsertLine(context: context, column: .nested, place: .column(id))
      } else {
        BlockLines(context: context, rows: rows, column: .nested)
      }
    }
    // The handles of a column's blocks hang in the space before it.
    .padding(.leading, -BlockColumn.nested.margin)
  }

  private func divider(after column: BlockID, _ index: Int, _ free: CGFloat) -> some View {
    ColumnDivider(
      identifier: BlocksAccessibilityID.part(.divider, column), isEditable: context.isEditable,
      changed: { pulled = ColumnShares.moved(ColumnShares.shares(of: block.id, in: context.tree), divider: index, by: delta($0, free)) },
      ended: { distance in
        pulled = nil
        context.model.perform { $0.moveDivider(after: column, by: delta(distance, free)) }
      }, stepped: { step in context.model.perform { $0.moveDivider(after: column, by: step * 50) } })
  }

  private func delta(_ distance: CGFloat, _ free: CGFloat) -> Int { free > 0 ? Int((distance / free * CGFloat(ColumnShares.whole)).rounded()) : 0 }
}

/// The strip between two columns. Only its first part is pulled; the rest is where the handles of the next column show.
private struct ColumnDivider: View {
  let identifier: String
  let isEditable: Bool
  let changed: (CGFloat) -> Void
  let ended: (CGFloat) -> Void
  let stepped: (Int) -> Void
  @Environment(\.layoutDirection) private var direction
  @State private var isHovered = false
  @GestureState private var isPulled = false

  init(identifier: String, isEditable: Bool, changed: @escaping (CGFloat) -> Void, ended: @escaping (CGFloat) -> Void, stepped: @escaping (Int) -> Void) {
    self.identifier = identifier
    self.isEditable = isEditable
    self.changed = changed
    self.ended = ended
    self.stepped = stepped
  }

  var body: some View {
    HStack(spacing: 0) {
      if isEditable {
        Rectangle().fill(isHovered || isPulled ? ShadowColor.accent : ShadowColor.borderSubtle).frame(width: isHovered || isPulled ? 2 : 1)
          .frame(width: Self.strip)
          .frame(maxHeight: .infinity)
          .contentShape(Rectangle())
          .onHover { isHovered = $0 }
          .resizePointer()
          .highPriorityGesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
              .updating($isPulled) { _, state, _ in state = true }
              .onChanged { changed(distance($0)) }
              .onEnded { ended(distance($0)) }
          )
          .accessibilityElement()
          .accessibilityLabel(Text("Width of the column before", tableName: "Blocks"))
          .accessibilityAdjustableAction { stepped($0 == .increment ? 1 : -1) }
          .accessibilityIdentifier(identifier)
      }
      Spacer(minLength: 0)
    }
    .frame(width: BlockMeasure.columnGap)
  }

  private func distance(_ drag: DragGesture.Value) -> CGFloat { direction == .rightToLeft ? -drag.translation.width : drag.translation.width }

  private static let strip: CGFloat = 12
}
