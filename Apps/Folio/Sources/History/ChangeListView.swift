import FolioCore
import Foundation
import ShadowDesignSystem
import SwiftUI

/// What is different between two versions, line by line, with long stretches nothing happened to folded away.
struct ChangeListView: View {
  let list: ChangeList
  /// Whether the newer side is the page as it is now.
  let isSinceVersion: Bool
  @State private var opened: Set<String> = []

  var body: some View {
    LazyVStack(alignment: .leading, spacing: Spacing.space2) {
      VStack(alignment: .leading, spacing: Spacing.space05) {
        (isSinceVersion ? Text("Changed since this version", tableName: "History") : Text("Changed in this version", tableName: "History"))
          .shadowFont(.headline)
          .foregroundStyle(ShadowColor.textPrimary)
          .accessibilityAddTraits(.isHeader)
        if let counts { Text(verbatim: counts).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary) }
      }
      .padding(.bottom, Spacing.space2)
      ForEach(list.page) { ChangeLineView(line: $0) }
      if !list.values.isEmpty { heading(Text("Properties", tableName: "History")) }
      ForEach(list.values) { ChangeLineView(line: $0) }
      if !list.definitions.isEmpty { heading(Text("Database", tableName: "History")) }
      ForEach(list.definitions) { ChangeLineView(line: $0) }
      if !list.sections.isEmpty, !(list.page + list.values + list.definitions).isEmpty { heading(Text("Blocks", tableName: "History")) }
      ForEach(list.sections) { section in
        switch section {
        case .lines(_, let lines): ForEach(lines) { ChangeLineView(line: $0) }
        case .folded(let id, let lines, let blocks):
          if opened.contains(id) { ForEach(lines) { ChangeLineView(line: $0) } } else { fold(id, blocks: blocks) }
        }
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(HistoryAccessibilityID.changes)
  }

  /// Of the page's blocks.
  private var counts: String? {
    var parts = [String]()
    if list.added > 0 { parts.append(String(localized: "\(list.added) blocks added", table: "History")) }
    if list.removed > 0 { parts.append(String(localized: "\(list.removed) blocks removed", table: "History")) }
    if list.changed > 0 { parts.append(String(localized: "\(list.changed) blocks changed", table: "History")) }
    return parts.isEmpty ? nil : parts.formatted(.list(type: .and, width: .narrow))
  }

  private func heading(_ title: Text) -> some View {
    title.shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary).padding(.top, Spacing.space3).accessibilityAddTraits(.isHeader)
  }

  private func fold(_ id: String, blocks: Int) -> some View {
    Button {
      opened.insert(id)
    } label: {
      Label(
        title: { Text("Show \(blocks) Unchanged Blocks", tableName: "History") }, icon: { Image(systemName: "arrow.up.and.line.horizontal.and.arrow.down") }
      )
      .shadowFont(.footnote)
      .foregroundStyle(ShadowColor.textSecondary)
      .frame(maxWidth: .infinity, minHeight: IconButton.side)
      .background(ShadowColor.surfaceWell, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(HistoryAccessibilityID.fold(RowKey.make(id)))
  }
}

private struct ChangeLineView: View {
  let line: ChangeLine

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.space2) {
      Group {
        if let symbol = line.mark.systemImage { Image(systemName: symbol) } else { Color.clear.frame(height: 1) }
      }
      .shadowFont(.footnote)
      .foregroundStyle(markColor)
      .frame(width: Spacing.space5)
      VStack(alignment: .leading, spacing: Spacing.space05) {
        if let title = line.title { Text(verbatim: title).shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary) }
        if !line.pieces.isEmpty { words }
        if !line.notes.isEmpty { Text(verbatim: line.notes.joined(separator: " \u{B7} ")).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary) }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.leading, CGFloat(line.depth) * Spacing.space4)
    .padding(.vertical, Spacing.space1)
    .padding(.horizontal, Spacing.space2)
    .background(fill, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: line.spoken))
  }

  /// A line that came or went whole is marked as a whole, one that changed word by word.
  private var words: some View {
    Text(DiffText.attributed(line.pieces, isWhole ? .plain : .merged))
      .strikethrough(line.mark == .removed)
      .shadowFont(line.type == .code ? .monoBody : line.type?.isHeading == true ? .headline : .body)
      .foregroundStyle(line.mark == .removed ? ShadowColor.dangerTextOnSubtle : line.mark == .added ? ShadowColor.successTextOnSubtle : ShadowColor.textPrimary)
      .textSelection(.enabled)
  }

  private var isWhole: Bool { line.mark == .added || line.mark == .removed }

  private var fill: Color {
    switch line.mark {
    case .added: ShadowColor.successBgSubtle
    case .removed: ShadowColor.dangerBgSubtle
    case .same, .changed, .moved: .clear
    }
  }

  private var markColor: Color {
    switch line.mark {
    case .added: ShadowColor.successTextOnSubtle
    case .removed: ShadowColor.dangerTextOnSubtle
    case .changed, .moved: ShadowColor.textSecondary
    case .same: .clear
    }
  }
}
