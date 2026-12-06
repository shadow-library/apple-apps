import ReaderCore
import ShadowDesignSystem
import SwiftUI

struct ContinueReadingCard: View {
  let entry: ContinueReadingEntry
  let content: ContentReads
  let open: (NovelID, ReadingAnchor?) -> Void
  @State private var chapter: ChapterRecord?

  private var item: LibraryEntry { entry.item }

  var body: some View {
    HStack(alignment: .top, spacing: Spacing.space4) {
      CoverView(request: CoverRequest(item: item), badges: CoverBadges(item: item)).frame(width: 84)
      VStack(alignment: .leading, spacing: Spacing.space2) {
        VStack(alignment: .leading, spacing: Spacing.space05) {
          Text("Continue reading", tableName: "Library")
            .shadowFont(.caption)
            .foregroundStyle(ShadowColor.accentText)
          Text(verbatim: item.work.title)
            .shadowFont(.headline)
            .foregroundStyle(ShadowColor.textPrimary)
            .lineLimit(2)
          place
            .shadowFont(.footnote)
            .foregroundStyle(ShadowColor.textSecondary)
            .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(LibraryAccessibilityID.continueCard)
        if let fraction = item.bookFraction {
          ProgressView(value: fraction).progressViewStyle(.shadowLinear)
            .accessibilityLabel(Text("\(LibraryText.percent(fraction)) read", tableName: "Library"))
        }
        resume
      }
    }
    .padding(Spacing.space4)
    .shadowCard()
    .task(id: ChapterLookup(novel: item.work.novel, chapter: entry.anchor.chapter, isOnDevice: item.isOnDevice)) { await lookUpChapter() }
  }

  private var place: Text {
    guard let chapter else { return LibraryText.place(of: item) }
    return Text("Ch. \(chapter.number) · \(chapter.title)", tableName: "Library")
  }

  @ViewBuilder
  private var resume: some View {
    if item.isOnDevice {
      Button {
        open(item.work.novel, entry.anchor)
      } label: {
        Text("Resume", tableName: "Library").frame(maxWidth: .infinity)
      }
      .buttonStyle(.shadowFilled)
      .controlSize(.large)
      .accessibilityIdentifier(LibraryAccessibilityID.continueResume)
    } else {
      NavigationLink(value: LibraryRoute.novel(item.work.novel)) {
        Label {
          Text("Show Download Options", tableName: "Library")
        } icon: {
          Image(systemName: "icloud.and.arrow.down")
        }
        .frame(maxWidth: .infinity)
      }
      .buttonStyle(.shadowTinted)
      .controlSize(.large)
      .accessibilityIdentifier(LibraryAccessibilityID.continueResume)
    }
  }

  private func lookUpChapter() async {
    guard item.isOnDevice else {
      chapter = nil
      return
    }
    let listing = try? await content.listing(of: item.work.novel)
    chapter = listing?.chapters.first { $0.record.chapter == entry.anchor.chapter }?.record
  }
}

private struct ChapterLookup: Hashable {
  let novel: NovelID
  let chapter: ChapterID
  let isOnDevice: Bool
}
