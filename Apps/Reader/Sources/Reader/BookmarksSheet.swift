import ReaderCore
import ShadowDesignSystem
import SwiftUI

struct BookmarksSheet: View {
  let model: ReaderModel
  @State private var isAdding = false
  @State private var removal: BookmarkRecord?
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let bookmarks = model.bookmarks
    Group {
      if bookmarks.isEmpty {
        ShadowContentUnavailable(
          Text("No bookmarks yet", tableName: "Reader"), systemImage: "bookmark",
          message: Text("Add a bookmark to come back to this paragraph later.", tableName: "Reader"), identifier: ReaderAccessibilityID.bookmarksEmpty)
      } else {
        List(bookmarks, id: \.id) { bookmark in row(bookmark).listRowBackground(Color.clear) }
          .listStyle(.plain)
      }
    }
    .shadowSheetHeader(
      Text("Bookmarks", tableName: "Reader"), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Done", tableName: "Reader"), identifier: ReaderAccessibilityID.bookmarksDone) { dismiss() },
      confirm: ShadowSheetConfirm(
        Text("Add Bookmark", tableName: "Reader"), systemImage: "bookmark", isDisabled: model.position == nil, identifier: ReaderAccessibilityID.bookmarksAdd
      ) { isAdding = true }
    )
    .presentationDetents([.medium, .large])
    .sheet(isPresented: $isAdding) { AddBookmarkSheet(model: model) }
    .shadowAlert(
      Text("Remove this bookmark?", tableName: "Reader"), isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }), presenting: removal
    ) { bookmark in
      Button(role: .destructive) {
        Task { await model.removeBookmark(bookmark) }
      } label: {
        Text("Remove Bookmark", tableName: "Reader")
      }
      .accessibilityIdentifier(ReaderAccessibilityID.removeBookmarkConfirm)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Reader")
      }
      .accessibilityIdentifier(ReaderAccessibilityID.removeBookmarkCancel)
    }
  }

  private func row(_ bookmark: BookmarkRecord) -> some View {
    let isAvailable = model.isAvailable(bookmark)
    return HStack(spacing: Spacing.space3) {
      Button {
        dismiss()
        Task { await model.open(bookmark) }
      } label: {
        VStack(alignment: .leading, spacing: Spacing.space1) {
          Text(verbatim: chapterName(bookmark))
            .shadowFont(.body)
            .foregroundStyle(isAvailable ? ShadowColor.textPrimary : ShadowColor.textTertiary)
          if let note = bookmark.note, !note.isEmpty {
            Text(verbatim: note)
              .shadowFont(.subheadline)
              .foregroundStyle(ShadowColor.textSecondary)
              .lineLimit(3)
          }
          if isAvailable {
            Text(Date(timeIntervalSince1970: Double(bookmark.createdAtMillis) / 1000), format: .dateTime.day().month().year())
              .shadowFont(.caption)
              .foregroundStyle(ShadowColor.textTertiary)
          } else {
            Text("This chapter isn’t in the novel anymore", tableName: "Reader")
              .shadowFont(.caption)
              .foregroundStyle(ShadowColor.textTertiary)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(!isAvailable)
      .accessibilityIdentifier(ReaderAccessibilityID.bookmarkRow(bookmark.id))
      Button {
        removal = bookmark
      } label: {
        Label {
          Text("Remove Bookmark", tableName: "Reader")
        } icon: {
          Image(systemName: "trash")
        }
        .labelStyle(.iconOnly)
        .frame(minWidth: ShadowMetrics.tapTarget, minHeight: ShadowMetrics.tapTarget)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .foregroundStyle(ShadowColor.textSecondary)
      .accessibilityIdentifier(ReaderAccessibilityID.removeBookmarkRow(bookmark.id))
    }
  }

  private func chapterName(_ bookmark: BookmarkRecord) -> String {
    guard let info = model.book?.info(bookmark.chapter) else { return String(localized: "Removed chapter", table: "Reader") }
    return ReaderText.chapterName(info)
  }
}

struct AddBookmarkSheet: View {
  let model: ReaderModel
  @State private var note = ""
  @State private var isSaving = false
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    Form {
      Section {
        TextField(text: $note, prompt: Text("Note", tableName: "Reader").shadowPrompt(), axis: .vertical) {
          Text("Note", tableName: "Reader")
        }
        .lineLimit(3...8)
        .accessibilityIdentifier(ReaderAccessibilityID.addBookmarkNote)
      } header: {
        if let chapter = model.currentChapter { ShadowSectionHeader(Text(verbatim: ReaderText.chapterName(chapter))) }
      } footer: {
        ShadowSectionFooter(Text("The bookmark marks the paragraph at the top of the page.", tableName: "Reader"))
      }
    }
    .formStyle(.grouped)
    .shadowSheetHeader(
      Text("Add Bookmark", tableName: "Reader"), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Cancel", tableName: "Reader"), isDisabled: isSaving, identifier: ReaderAccessibilityID.addBookmarkCancel) { dismiss() },
      confirm: ShadowSheetConfirm(Text("Save", tableName: "Reader"), isDisabled: isSaving, submitShortcut: true, identifier: ReaderAccessibilityID.addBookmarkSave) {
        isSaving = true
        Task {
          await model.addBookmark(note: note)
          dismiss()
        }
      }
    )
    .presentationDetents([.medium])
  }
}
