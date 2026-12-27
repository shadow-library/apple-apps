import FolioCore
import ShadowDesignSystem
import SwiftUI

/// On touch, what can be done with the blocks that are chosen, within reach of a thumb.
struct SelectBar: View {
  let context: BlockContext

  private var ids: [BlockID] { if case .blocks(let ids) = context.model.selection { ids } else { [] } }

  var body: some View {
    let ids = ids
    ShadowGlassGroup {
      VStack(spacing: Spacing.space1) {
        HStack {
          Button {
            context.selectEverything()
          } label: {
            Text("Select All", tableName: "Blocks").frame(minHeight: ShadowMetrics.tapTarget).contentShape(Rectangle())
          }
          .accessibilityIdentifier(BlocksAccessibilityID.selectAll)
          Spacer(minLength: Spacing.space2)
          Text("\(ids.count) selected", tableName: "Blocks").shadowFont(.headline).lineLimit(1).minimumScaleFactor(0.7)
            .accessibilityIdentifier(BlocksAccessibilityID.selectCount)
          Spacer(minLength: Spacing.space2)
          Button {
            context.surface.isSelecting = false
            context.model.select(.none, in: context.view)
          } label: {
            Text("Done", tableName: "Blocks").fontWeight(.semibold).frame(minHeight: ShadowMetrics.tapTarget).contentShape(Rectangle())
          }
          .accessibilityIdentifier(BlocksAccessibilityID.selectDone)
        }
        HStack(spacing: 0) {
          action(Text("Copy", tableName: "Blocks"), "doc.on.doc", BlocksAccessibilityID.selectCopy) { context.copySelection() }
          action(Text("Duplicate", tableName: "Blocks"), "plus.square.on.square", BlocksAccessibilityID.selectDuplicate) { context.perform { $0.duplicate(ids) } }
          action(Text("Move Up", tableName: "Blocks"), "arrow.up", BlocksAccessibilityID.selectMoveUp) { context.perform { $0.moveUp(ids) } }
          action(Text("Move Down", tableName: "Blocks"), "arrow.down", BlocksAccessibilityID.selectMoveDown) { context.perform { $0.moveDown(ids) } }
          action(Text("Delete", tableName: "Blocks"), "trash", BlocksAccessibilityID.selectDelete, role: .destructive) {
            // The caret that would go to the text above would end the choosing.
            context.perform { $0.delete(ids) == nil ? nil : $0.select(.none) }
          }
          Menu {
            Group {
              if let id = ids.first { BlockMenuContent(context: context, id: id) }
            }
            .shadowMenuContent()
          } label: {
            Image(systemName: "ellipsis").frame(maxWidth: .infinity, minHeight: ShadowMetrics.tapTarget).contentShape(Rectangle())
          }
          .accessibilityLabel(Text("More", tableName: "Blocks"))
          .accessibilityIdentifier(BlocksAccessibilityID.selectMore)
        }
        .disabled(ids.isEmpty)
      }
      .buttonStyle(.plain)
      .padding(.horizontal, Spacing.space4)
      .padding(.vertical, Spacing.space2)
      .shadowGlass(in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
    }
    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    .frame(maxWidth: 520)
    .padding(.horizontal, Spacing.space3)
    .padding(.bottom, Spacing.space1)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(BlocksAccessibilityID.selectBar)
  }

  private func action(_ title: Text, _ systemImage: String, _ identifier: String, role: ButtonRole? = nil, _ run: @escaping () -> Void) -> some View {
    Button(role: role, action: run) {
      Image(systemName: systemImage).foregroundStyle(role == .destructive ? ShadowColor.destructiveLabel : ShadowColor.textPrimary)
        .frame(maxWidth: .infinity, minHeight: ShadowMetrics.tapTarget)
        .contentShape(Rectangle())
    }
    .accessibilityLabel(title)
    .accessibilityIdentifier(identifier)
  }
}
