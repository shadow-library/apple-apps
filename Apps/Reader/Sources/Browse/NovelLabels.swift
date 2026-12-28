import ReaderCore
import ShadowDesignSystem
import SwiftUI

struct NovelLabels: View {
  let genres: [NovelGenre]
  let tags: [String]
  var genreIdentifier: (String) -> String? = { _ in nil }
  var tagIdentifier: (String) -> String? = { _ in nil }

  var body: some View {
    if !genres.isEmpty {
      group(Text("Genres", tableName: "Browse")) {
        ForEach(genres, id: \.self) { genre in ShadowTag(Text(verbatim: genre.rawValue), identifier: genreIdentifier(genre.rawValue)) }
      }
    }
    if !tags.isEmpty {
      group(Text("Tags", tableName: "Browse")) {
        ForEach(tags, id: \.self) { tag in ShadowTag(Text(verbatim: tag), systemImage: BrowseText.tagSymbol, identifier: tagIdentifier(tag)) }
      }
    }
  }

  private func group(_ title: Text, @ViewBuilder labels: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      ShadowSectionHeader(title)
      ShadowFlowLayout { labels() }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(title)
  }
}
