import FolioCore
import ShadowDesignSystem
import SwiftUI
import UniformTypeIdentifiers

/// What is under the pointer while blocks are dragged: the first words, and how many blocks there are.
struct DragLabel: View {
  let words: String
  let count: Int

  var body: some View {
    HStack(spacing: Spacing.space2) {
      Text(verbatim: words).shadowFont(.callout).foregroundStyle(ShadowColor.textPrimary).lineLimit(1)
      if count > 1 {
        Text(verbatim: count.formatted()).shadowFont(.footnote).monospacedDigit().foregroundStyle(ShadowColor.onAccent)
          .padding(.horizontal, Spacing.space2)
          .padding(.vertical, Spacing.space05)
          .background(ShadowColor.accent, in: Capsule())
      }
    }
    .padding(.horizontal, Spacing.space3)
    .padding(.vertical, Spacing.space2)
    .frame(maxWidth: 280, alignment: .leading)
    .fixedSize()
    .background(ShadowColor.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    .overlay { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).strokeBorder(ShadowColor.borderDefault) }
  }

  static func words(for ids: [BlockID], in tree: BlockTree) -> String {
    let words = ids.lazy.compactMap { tree.text(at: .text($0))?.plain }.first { !$0.isEmpty } ?? BlockNames.title(of: ids.first.flatMap { tree[$0] })
    return String(words.prefix(60))
  }
}

extension BlockContext {
  func dragLabel(for ids: [BlockID]) -> DragLabel { DragLabel(words: DragLabel.words(for: ids, in: tree), count: ids.count) }

  func representations(of ids: [BlockID]) -> [BlockPasteboard.Representation] {
    let branches = model.editor.copy(ids)
    return BlockPasteboard.representations(of: branches, titles: surface.titles(in: branches))
  }

  /// A click or a tap on a block's handle with a key held: Shift takes everything up to the block, Command takes it in or out.
  func choose(_ id: BlockID, extending: Bool = false, toggling: Bool = false) {
    if extending, let cursor = BlockCursor(surface.cursor, in: model.selection.blockIDs) {
      model.activate(view)
      model.selectBlocks(from: cursor.anchor, to: id)
      surface.cursor = BlockCursor(anchor: cursor.anchor, lead: id)
    } else if toggling {
      let chosen = if case .blocks(let ids) = model.selection { ids } else { [BlockID]() }
      let new = BlockChoice.toggled(id, in: chosen, tree)
      model.select(new.isEmpty ? .none : .blocks(new), in: view)
      surface.cursor = BlockCursor(anchor: id, lead: id)
    } else {
      model.select(.blocks([id]), in: view)
      surface.cursor = BlockCursor(anchor: id, lead: id)
    }
  }

  /// The blocks a menu opened on a block is about: the selection the block is in, else the block, which is selected then.
  func targets(at id: BlockID) -> [BlockID] {
    if case .blocks(let ids) = model.selection, ids.contains(id) || ids.contains(where: { tree.isInside(id, $0) }) { return ids }
    return [id]
  }
}

nonisolated enum BlockChoice {
  /// A block taken into the chosen ones or out of them. What is nested in a chosen block is chosen with it.
  static func toggled(_ id: BlockID, in chosen: [BlockID], _ tree: BlockTree) -> [BlockID] {
    if chosen.contains(id) { return chosen.filter { $0 != id } }
    if let holder = chosen.first(where: { tree.isInside(id, $0) }) { return chosen.filter { $0 != holder } }
    return chosen.filter { !tree.isInside($0, id) } + [id]
  }
}
