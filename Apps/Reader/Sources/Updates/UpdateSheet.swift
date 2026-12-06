import ReaderCore
import ShadowDesignSystem
import SwiftUI

struct UpdateSheet: View {
  let review: UpdateReview
  let confirm: () -> Void
  let cancel: () -> Void

  private var update: AvailableUpdate { review.update }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        Text(verbatim: update.title)
          .shadowFont(.title3)
          .foregroundStyle(ShadowColor.textPrimary)
          .accessibilityAddTraits(.isHeader)
        callouts
        ShadowGroupedSection {
          if update.isFirstDownload {
            countRow(Text("Chapters", tableName: "Updates"), update.newChapters.count)
          } else {
            countRow(Text("New chapters", tableName: "Updates"), update.newChapters.count)
            Divider()
            countRow(Text("Revised chapters", tableName: "Updates"), update.revisedChapters.count)
            Divider()
            countRow(Text("No longer in source", tableName: "Updates"), update.removedChapters.count)
            Divider()
            countRow(Text("Unchanged", tableName: "Updates"), update.unchangedCount)
          }
          if update.missingImages > 0 {
            Divider()
            countRow(Text("Images", tableName: "Updates"), update.missingImages)
          }
          Divider()
          ShadowListRow(title: Text("To download", tableName: "Updates"), value: Text(verbatim: UpdatesText.bytes(review.bytes)))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(UpdatesAccessibilityID.sheetBytes)
        } header: {
          ShadowSectionHeader(Text("What this update changes", tableName: "Updates"))
        } footer: {
          Text("Your place, bookmarks and status are kept. Unchanged chapters aren’t downloaded again.", tableName: "Updates")
        }
        chapterList(Text("New", tableName: "Updates"), update.newChapters)
        chapterList(Text("Revised", tableName: "Updates"), update.revisedChapters)
        chapterList(Text("No longer in source, kept on this device", tableName: "Updates"), update.removedChapters)
      }
      .padding(.vertical, Spacing.space4)
      .frame(maxWidth: ShadowMetrics.readableWidth, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .shadowSheetHeader(
      update.isFirstDownload ? Text("Download Novel", tableName: "Updates") : Text("Update Novel", tableName: "Updates"),
      cancel: ShadowSheetCancel(Text("Cancel", tableName: "Updates"), identifier: UpdatesAccessibilityID.sheetCancel, action: cancel),
      confirm: ShadowSheetConfirm(
        update.isFirstDownload ? Text("Download", tableName: "Updates") : Text("Update", tableName: "Updates"),
        isDisabled: update.limitExceeded != nil || !update.hasChanges, submitShortcut: true, identifier: UpdatesAccessibilityID.sheetConfirm, action: confirm)
    )
    .shadowSheetStyle(.form)
  }

  @ViewBuilder
  private var callouts: some View {
    if let limit = update.limitExceeded {
      ShadowCallout(
        Text("Too large to download", tableName: "Updates"), message: UpdateStateText.limitText(limit), intent: .danger, identifier: UpdatesAccessibilityID.sheetLimit)
    }
    if !update.hasChanges {
      ShadowCallout(
        Text("Nothing to update", tableName: "Updates"), message: Text("Your copy already matches the catalog.", tableName: "Updates"), intent: .info,
        identifier: UpdatesAccessibilityID.sheetNothing)
    }
    if update.replacesLocalRevision {
      ShadowCallout(
        Text("Replaces your copy", tableName: "Updates"),
        message: Text("Your copy wasn’t published by this catalog. Its chapters are replaced by the catalog’s; ones the catalog doesn’t list are kept.", tableName: "Updates"),
        intent: .warning, identifier: UpdatesAccessibilityID.sheetReplaces)
    }
    if review.isMetered, review.bytes > 0 {
      ShadowCallout(
        Text("On a metered connection", tableName: "Updates"),
        message: Text("This downloads \(UpdatesText.bytes(review.bytes)) over a connection that may cost you data.", tableName: "Updates"), intent: .warning,
        systemImage: "antenna.radiowaves.left.and.right", identifier: UpdatesAccessibilityID.sheetMetered)
    }
    if update.usesNumberIdentity {
      ShadowCallout(
        Text("Chapters are matched by number", tableName: "Updates"),
        message: Text("This catalog doesn’t name its chapters, so they’re matched by number. If chapters were inserted or reordered, your place may move.", tableName: "Updates"),
        intent: .warning, identifier: UpdatesAccessibilityID.sheetNumberIdentity)
    }
  }

  private func countRow(_ title: Text, _ count: Int) -> some View {
    ShadowListRow(title: title, value: Text(count, format: .number)).accessibilityElement(children: .combine)
  }

  @ViewBuilder
  private func chapterList(_ title: Text, _ chapters: [UpdateChapter]) -> some View {
    if !chapters.isEmpty {
      ShadowGroupedSection {
        ForEach(Array(chapters.prefix(Self.shownChapters)), id: \.id) { chapter in
          ShadowListRow(
            title: Text("\(chapter.number). \(chapter.title)", tableName: "Updates"), value: chapter.bytes > 0 ? Text(verbatim: UpdatesText.bytes(chapter.bytes)) : nil
          )
          .accessibilityElement(children: .combine)
        }
        if chapters.count > Self.shownChapters {
          ShadowListRow(title: Text("And \(chapters.count - Self.shownChapters) more", tableName: "Updates"))
        }
      } header: {
        ShadowSectionHeader(title)
      }
    }
  }

  private static let shownChapters = 20
}
