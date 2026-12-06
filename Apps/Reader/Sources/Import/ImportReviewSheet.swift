import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct ImportReviewSheet: View {
  let review: ImportReview
  let isApplying: Bool
  let confirm: () -> Void
  let cancel: () -> Void

  private var preview: ImportPreview { review.preview }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        header
        if !review.canApply {
          ShadowCallout(
            Text("Nothing to change", tableName: "Import"), message: Text("This file matches the novel in your library.", tableName: "Import"), intent: .info,
            identifier: ImportAccessibilityID.reviewNoChanges)
        }
        changes
        if preview.usesNumberIdentity {
          ShadowCallout(
            Text("Chapters are matched by number", tableName: "Import"),
            message: Text(
              "This file doesn’t name its chapters, so they’re matched by number. If chapters were inserted or reordered, your place may move.",
              tableName: "Import"), intent: .warning, identifier: ImportAccessibilityID.reviewNumberIdentity)
        }
        ForEach(Array(review.warnings.enumerated()), id: \.offset) { index, warning in
          ShadowCallout(ImportWarningText.title(warning), message: ImportWarningText.message(warning), intent: .warning, identifier: ImportAccessibilityID.reviewWarning(index))
        }
      }
      .padding(.vertical, Spacing.space4)
      .frame(maxWidth: ShadowMetrics.readableWidth, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .overlay {
      if isApplying {
        ProgressView { Text("Storing chapters…", tableName: "Import") }
          .padding(Spacing.space5)
          .background(ShadowColor.surfaceRaised, in: RoundedRectangle(cornerRadius: Radius.xl, style: .continuous))
          .accessibilityIdentifier(ImportAccessibilityID.reviewApplying)
      }
    }
    .shadowSheetHeader(
      review.isUpdate ? Text("Update Novel", tableName: "Import") : Text("Add to Library", tableName: "Import"),
      cancel: ShadowSheetCancel(Text("Cancel", tableName: "Import"), isDisabled: isApplying, identifier: ImportAccessibilityID.reviewCancel, action: cancel),
      confirm: ShadowSheetConfirm(
        review.isUpdate ? Text("Update", tableName: "Import") : Text("Add", tableName: "Import"), isDisabled: !review.canApply || isApplying, submitShortcut: true,
        identifier: ImportAccessibilityID.reviewConfirm, action: confirm)
    )
    .interactiveDismissDisabled(isApplying)
    .shadowSheetStyle(.form)
  }

  private var header: some View {
    HStack(alignment: .top, spacing: Spacing.space4) {
      ImportCoverPreview(review: review).frame(width: 88)
      VStack(alignment: .leading, spacing: Spacing.space1) {
        Text(verbatim: preview.title)
          .shadowFont(.title3)
          .foregroundStyle(ShadowColor.textPrimary)
          .fixedSize(horizontal: false, vertical: true)
        if let author = preview.author {
          Text(verbatim: author).shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
        }
        Group {
          if review.isUpdate {
            Text("Already in your library", tableName: "Import")
          } else {
            Text("New to your library", tableName: "Import")
          }
        }
        .shadowFont(.footnote)
        .foregroundStyle(ShadowColor.accentText)
        .accessibilityIdentifier(ImportAccessibilityID.reviewStatus)
      }
    }
    .accessibilityElement(children: .contain)
  }

  private var changes: some View {
    ShadowGroupedSection {
      if review.isUpdate {
        countRow(Text("New chapters", tableName: "Import"), preview.newCount, identifier: ImportAccessibilityID.reviewNewCount)
        Divider()
        countRow(Text("Revised chapters", tableName: "Import"), preview.changedCount, identifier: ImportAccessibilityID.reviewRevisedCount)
        Divider()
        countRow(Text("Unchanged", tableName: "Import"), preview.sameCount, identifier: ImportAccessibilityID.reviewUnchangedCount)
        if preview.removedCount > 0 {
          Divider()
          countRow(Text("No longer in source", tableName: "Import"), preview.removedCount, identifier: ImportAccessibilityID.reviewRemovedCount)
        }
      } else {
        countRow(Text("Chapters", tableName: "Import"), preview.newCount, identifier: ImportAccessibilityID.reviewChapterCount)
      }
      Divider()
      ShadowListRow(title: Text("To store", tableName: "Import"), value: Text(verbatim: StorageText.bytes(preview.bytesToStore)))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(ImportAccessibilityID.reviewBytes)
    } header: {
      ShadowSectionHeader(Text("What this file changes", tableName: "Import"))
    } footer: {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        if review.isUpdate {
          Text("Your place, bookmarks and status are kept. Unchanged chapters aren’t stored again.", tableName: "Import")
        } else {
          Text("The novel is added to your library and stays readable without a connection.", tableName: "Import")
        }
        if preview.removedCount > 0 {
          Text("Chapters missing from this file stay readable and are marked as no longer in the source.", tableName: "Import")
        }
      }
    }
  }

  private func countRow(_ title: Text, _ count: Int, identifier: String) -> some View {
    ShadowListRow(title: title, value: Text(count, format: .number))
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier(identifier)
  }
}

private struct ImportCoverPreview: View {
  let review: ImportReview
  @Environment(\.displayScale) private var displayScale
  @State private var image: CGImage?

  var body: some View {
    ZStack {
      if let image {
        Color.clear
          .aspectRatio(CoverAspect.ratio, contentMode: .fit)
          .overlay { Image(decorative: image, scale: displayScale).resizable().scaledToFill() }
          .clipShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
          .accessibilityHidden(true)
      } else {
        CoverView(request: review.coverRequest)
      }
    }
    .task(id: review.id) {
      guard let data = review.preview.cover?.data else { return }
      image = await CoverBitmapDecoder.downsample(data, toFill: CoverPixels(points: 88, scale: displayScale))
    }
  }
}

enum ImportWarningText {
  static func title(_ warning: ImportWarning) -> Text {
    switch warning {
    case .usesNumberIdentity: Text("Chapters are matched by number", tableName: "Import")
    case .unverifiedChapters: Text("Some chapters can’t be checked", tableName: "Import")
    case .missingImage, .unsupportedImage, .imageTooLarge: Text("An image was left out", tableName: "Import")
    }
  }

  static func message(_ warning: ImportWarning) -> Text {
    switch warning {
    case .usesNumberIdentity:
      Text("This file doesn’t name its chapters, so they’re matched by their numbers.", tableName: "Import")
    case .unverifiedChapters(let count):
      Text("\(count) chapters have no checksum, so damage to them can’t be detected.", tableName: "Import")
    case .missingImage(let file): Text("The file lists \(file) but doesn’t contain it.", tableName: "Import")
    case .unsupportedImage(let file): Text("\(file) isn’t an image format the reader can show.", tableName: "Import")
    case .imageTooLarge(let file): Text("\(file) is larger than an image may be.", tableName: "Import")
    }
  }
}
