import NovelForgeCore
import ShadowDesignSystem
import SwiftUI

struct NovelRow: View {
  let entry: LibraryEntry
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space05) {
      Text(verbatim: entry.novel.displayTitle)
        .shadowFont(.body)
        .shadowSidebarRowForeground(.textPrimary)
        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
      if entry.novel.hasDistinctName {
        Text(verbatim: entry.novel.name).shadowFont(.footnote).shadowSidebarRowForeground(.textSecondary).lineLimit(typeSize.isAccessibilitySize ? nil : 1)
      }
      progress.shadowFont(.footnote).shadowSidebarRowForeground(.textSecondary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier(LibraryAccessibilityID.novelRow(entry.novel.id))
  }

  @ViewBuilder
  private var progress: some View {
    switch entry.chapters {
    case .available(let tally): Text("Chapters \(tally.finals)/\(tally.known)", tableName: "Library")
    case .unavailable: Label(title: { Text("Progress unavailable", tableName: "Library") }, icon: { Image(systemName: "exclamationmark.triangle") })
    }
  }
}
