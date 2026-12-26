import ReaderCore
import ShadowDesignSystem
import SwiftUI

nonisolated enum ContentsMarks {
  static func marks(for listing: ContentListing, progress: MergedProgress?, reading chapter: ChapterID?) -> [ChapterMark] {
    let marks = ChapterMarks.marks(for: listing, progress: progress)
    guard let chapter, let readingIndex = marks.firstIndex(where: { $0.id == chapter }) else { return marks }
    return marks.enumerated().map { index, mark in
      let state: ChapterReadState
      if index == readingIndex {
        state = .current
      } else if mark.state == .current {
        state = index < readingIndex ? .read : .unread
      } else {
        state = mark.state
      }
      return ChapterMark(chapter: mark.chapter, state: state, change: mark.change)
    }
  }
}

struct ContentsSheet: View {
  let model: ReaderModel
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    let marks = model.listing.map { ContentsMarks.marks(for: $0, progress: model.item?.progress, reading: model.position?.chapter) } ?? []
    ScrollViewReader { proxy in
      List(marks) { mark in
        row(mark).id(mark.id).listRowBackground(Color.clear)
      }
      .listStyle(.plain)
      .onAppear {
        if let current = model.position?.chapter { proxy.scrollTo(current, anchor: .center) }
      }
    }
    .shadowSheetHeader(
      Text("Contents", tableName: "Reader"), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Close", tableName: "Reader"), identifier: ReaderAccessibilityID.contentsClose) { dismiss() }
    )
    .presentationDetents([.medium, .large])
  }

  private func row(_ mark: ChapterMark) -> some View {
    let info = ReaderChapterInfo(mark.chapter)
    return Button {
      dismiss()
      Task { await model.goToChapter(mark.id) }
    } label: {
      HStack(spacing: Spacing.space3) {
        Image(systemName: symbol(mark.state))
          .foregroundStyle(mark.state == .unread ? ShadowColor.textTertiary : ShadowColor.accent)
          .accessibilityHidden(true)
        titleLayout {
          Text(verbatim: ReaderText.chapterName(info))
            .foregroundStyle(ShadowColor.textPrimary)
            .fontWeight(mark.state == .current ? .semibold : .regular)
            .frame(maxWidth: .infinity, alignment: .leading)
          if let change = mark.change {
            ShadowBadge(ContentsText.change(change), intent: change == .updated ? .accent : .warning)
          }
        }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityValue(ContentsText.state(mark.state))
    .accessibilityIdentifier(ReaderAccessibilityID.chapterRow(mark.id.text))
  }

  private var titleLayout: AnyLayout {
    dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.space1)) : AnyLayout(HStackLayout(spacing: Spacing.space3))
  }

  private func symbol(_ state: ChapterReadState) -> String {
    switch state {
    case .read: "checkmark.circle.fill"
    case .current: "circle.lefthalf.filled"
    case .unread: "circle"
    }
  }
}

enum ContentsText {
  static func change(_ change: ChapterMarkChange) -> Text {
    switch change {
    case .updated: Text("New or revised", tableName: "Reader")
    case .noLongerInSource: Text("No longer in source", tableName: "Reader")
    }
  }

  static func state(_ state: ChapterReadState) -> Text {
    switch state {
    case .read: Text("Read", tableName: "Reader")
    case .current: Text("You’re here", tableName: "Reader")
    case .unread: Text("Unread", tableName: "Reader")
    }
  }
}
