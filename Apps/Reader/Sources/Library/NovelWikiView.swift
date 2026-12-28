import ReaderCore
import ShadowDesignSystem
import SwiftUI

struct NovelWikiView: View {
  let listing: ContentListing
  let place: WikiPlace
  let content: ContentReads
  @State private var wiki: NovelWiki?
  @State private var isLoaded = false
  @State private var search = ""

  var body: some View {
    let pages = (wiki?.pages(at: place) ?? []).filter(matches)
    LazyVStack(alignment: .leading, spacing: Spacing.space5) {
      if wiki != nil {
        TextField(text: $search, prompt: Text("Search the wiki", tableName: "Library").shadowPrompt()) { Text("Search the wiki", tableName: "Library") }
          .autocorrectionDisabled()
          .shadowField(isFocused: false)
          .accessibilityIdentifier(LibraryAccessibilityID.wikiSearch)
        ForEach(GalleryGroup.wikiOrder) { group in
          let listed = pages.filter { GalleryGroup($0.kind) == group }
          if !listed.isEmpty { section(group, listed) }
        }
      }
      if isLoaded, pages.isEmpty { empty }
    }
    .task(id: listing.book?.wiki) {
      let json = listing.book?.wiki
      wiki = await Task.detached { json.flatMap(NovelWiki.init(json:)) }.value
      isLoaded = true
    }
  }

  private func matches(_ page: WikiPage) -> Bool {
    let text = search.trimmingCharacters(in: .whitespaces)
    return text.isEmpty || ([page.name, page.about] + page.facts.map(\.text)).contains { $0.localizedStandardContains(text) }
  }

  private func section(_ group: GalleryGroup, _ pages: [WikiPage]) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      ShadowSectionHeader(LibraryText.wiki(group))
      ForEach(pages) { page in WikiCard(page: page, picture: picture(of: page), content: content) }
    }
  }

  private func picture(of page: WikiPage) -> BookImageRecord? {
    page.picture.flatMap { digest in listing.images.first { $0.sha256 == digest && $0.blob != nil } }
  }

  @ViewBuilder
  private var empty: some View {
    if wiki == nil {
      ShadowContentUnavailable(
        Text("This wiki can’t be shown", tableName: "Library"), systemImage: "book.closed", message: Text("Update Shadow Reader to see it.", tableName: "Library"),
        identifier: LibraryAccessibilityID.wikiEmpty)
    } else if search.isEmpty {
      ShadowContentUnavailable(
        Text("Nothing to show yet", tableName: "Library"), systemImage: "book.closed", message: Text("The wiki fills up as you read.", tableName: "Library"),
        identifier: LibraryAccessibilityID.wikiEmpty)
    } else {
      ShadowContentUnavailable(
        Text("No matches", tableName: "Library"), systemImage: "magnifyingglass", message: Text("Nothing you have read about matches.", tableName: "Library"),
        identifier: LibraryAccessibilityID.wikiEmpty)
    }
  }
}

private struct WikiCard: View {
  let page: WikiPage
  let picture: BookImageRecord?
  let content: ContentReads
  @State private var isOpen = false

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      if page.facts.isEmpty {
        summary
      } else {
        Button {
          withAnimation(.snappy) { isOpen.toggle() }
        } label: {
          summary.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isOpen ? Text("Open", tableName: "Library") : Text("Closed", tableName: "Library"))
        .accessibilityIdentifier(LibraryAccessibilityID.wikiRow(page.id))
        if isOpen { ForEach(page.facts, id: \.name) { fact in row(fact) } }
      }
    }
    .padding(Spacing.space4)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(ShadowColor.surfaceRaised, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
  }

  private var summary: some View {
    HStack(alignment: .top, spacing: Spacing.space3) {
      if let picture { GalleryPictureView(image: picture, content: content).frame(width: 64) }
      VStack(alignment: .leading, spacing: Spacing.space1) {
        Text(verbatim: page.name).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
        Text(verbatim: page.about).shadowFont(.callout).foregroundStyle(ShadowColor.textSecondary)
      }
      .multilineTextAlignment(.leading)
      .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
      if !page.facts.isEmpty {
        Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(ShadowColor.textTertiary).rotationEffect(.degrees(isOpen ? 180 : 0)).accessibilityHidden(true)
      }
    }
  }

  private func row(_ fact: WikiPage.Fact) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space05) {
      Text(verbatim: fact.name).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      Text(verbatim: fact.text).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary)
      if let before = fact.earlier.last?.text { Text("Before: \(before)", tableName: "Library").shadowFont(.footnote).foregroundStyle(ShadowColor.textTertiary) }
    }
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityElement(children: .combine)
  }
}
