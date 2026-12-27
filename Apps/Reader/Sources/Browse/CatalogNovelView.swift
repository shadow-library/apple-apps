import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import ShadowReading
import SwiftUI

struct CatalogNovelView: View {
  let hooks: BrowseHooks
  @State private var model: CatalogNovelModel
  @Environment(\.openURL) private var openURL

  init(source: UUID, novel: NovelID, context: BrowseContext, hooks: BrowseHooks) {
    self.hooks = hooks
    _model = State(initialValue: CatalogNovelModel(source: source, novel: novel, context: context))
  }

  var body: some View {
    ScrollView {
      Group {
        switch model.entry {
        case .loading:
          ProgressView().frame(maxWidth: .infinity, minHeight: 200).accessibilityIdentifier(BrowseAccessibilityID.novelLoading)
        case .failed(let error):
          ShadowContentUnavailable(Text("This novel couldn’t be read", tableName: "Browse"), kind: .error, message: error.text, identifier: BrowseAccessibilityID.failed)
        case .loaded(nil):
          ShadowContentUnavailable(
            Text("Not in this catalog anymore", tableName: "Browse"), systemImage: "questionmark.folder",
            message: Text("The catalog no longer lists this novel. Refresh Browse to see what it publishes now.", tableName: "Browse"),
            identifier: BrowseAccessibilityID.novelMissing)
        case .loaded(let entry?):
          page(entry)
        }
      }
      .padding(.horizontal, Spacing.space4)
      .padding(.bottom, Spacing.space6)
      .frame(maxWidth: ShadowMetrics.readableWidth, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .navigationTitle(Text(verbatim: model.entry.value??.title ?? ""))
    .shadowScreen(.pushed)
    .task { await model.observe() }
    .task {
      await model.load()
      await model.measureDownload()
    }
    .shadowAlert(
      Text(verbatim: model.failure?.headline ?? ""), isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil } }),
      presenting: model.failure
    ) { _ in
      Button {
        model.failure = nil
      } label: {
        Text("OK", tableName: "Browse")
      }
      .accessibilityIdentifier(BrowseAccessibilityID.novelAlertOK)
    } message: { failure in
      if let detail = failure.detail { Text(verbatim: detail) }
    }
    .shadowAlert(
      Text("Report this novel?", tableName: "Browse"),
      isPresented: Binding(get: { model.reporting != nil }, set: { if !$0 { model.reporting = nil } }), presenting: model.reporting
    ) { link in
      Button {
        openURL(link.url)
      } label: {
        switch link {
        case .email: Text("Write Email", tableName: "Browse")
        case .web: Text("Open Report Page", tableName: "Browse")
        }
      }
      .accessibilityIdentifier(BrowseAccessibilityID.novelReportConfirm)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Browse")
      }
      .accessibilityIdentifier(BrowseAccessibilityID.novelReportCancel)
    } message: { link in
      switch link {
      case .email(let address, _):
        Text(
          "This opens a new email to \(address), the address the catalog gives for reports. Shadow Reader sends nothing itself; the catalog’s operator decides what happens next.",
          tableName: "Browse")
      case .web(let host, _):
        Text(
          "This opens \(host), the page the catalog gives for reports, in your browser. The catalog’s operator decides what happens next.", tableName: "Browse")
      }
    }
  }

  private func page(_ entry: ShardEntry) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space5) {
      HStack(alignment: .top, spacing: Spacing.space4) {
        if let request = model.coverRequest { CoverView(request: request).frame(width: 112) }
        VStack(alignment: .leading, spacing: Spacing.space1) {
          Text(verbatim: entry.title).shadowFont(.title2).foregroundStyle(ShadowColor.textPrimary).accessibilityAddTraits(.isHeader)
          if let author = entry.author { Text(verbatim: author).shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary) }
          chapterLine(entry).shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
          if let status = BrowseText.status(entry.status) { status.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary) }
          if model.isInLibrary {
            ShadowBadge(Text("In Library", tableName: "Browse"), intent: .success).accessibilityIdentifier(BrowseAccessibilityID.novelInLibrary)
          }
        }
      }
      actions(entry)
      report
      if !entry.genres.isEmpty {
        ShadowFlowLayout {
          ForEach(entry.genres, id: \.self) { genre in ShadowTag(Text(verbatim: genre.rawValue), identifier: BrowseAccessibilityID.novelGenre(genre.rawValue)) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Genres", tableName: "Browse"))
      }
      if !entry.tags.isEmpty {
        ShadowFlowLayout {
          ForEach(entry.tags, id: \.self) { tag in ShadowTag(Text(verbatim: tag), identifier: BrowseAccessibilityID.novelTag(tag)) }
        }
      }
      if let description = entry.description, !description.isEmpty {
        Text(verbatim: description).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary).textSelection(.enabled)
      }
      ShadowGroupedSection {
        if let summary = model.summary {
          ShadowListRow(title: Text("Catalog", tableName: "Browse"), value: Text(verbatim: summary.name))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(BrowseAccessibilityID.novelSource)
          Divider()
        }
        if let words = entry.words {
          ShadowListRow(title: Text("Words", tableName: "Browse"), value: Text(words, format: .number)).accessibilityElement(children: .combine)
          Divider()
        }
        if let language = entry.language {
          ShadowListRow(title: Text("Language", tableName: "Browse"), value: Text(verbatim: BrowseText.language(language))).accessibilityElement(children: .combine)
          Divider()
        }
        if let updated = entry.updatedAtMillis.map({ Date(timeIntervalSince1970: TimeInterval($0) / 1000) }) {
          ShadowListRow(title: Text("Updated", tableName: "Browse"), value: Text(updated, format: .dateTime.year().month().day())).accessibilityElement(children: .combine)
          Divider()
        }
        ShadowListRow(title: Text("Source revision", tableName: "Browse"), value: Text(verbatim: String(entry.revision.prefix(12))))
          .accessibilityElement(children: .combine)
      } header: {
        ShadowSectionHeader(Text("Details", tableName: "Browse"))
      }
    }
    .padding(.top, Spacing.space4)
  }

  private func chapterLine(_ entry: ShardEntry) -> Text {
    if let planned = entry.plannedChapters, planned > entry.chapters {
      return Text("\(entry.chapters) of about \(planned) chapters", tableName: "Browse")
    }
    return Text("\(entry.chapters) chapters", tableName: "Browse")
  }

  @ViewBuilder
  private func actions(_ entry: ShardEntry) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      if model.isOnDevice {
        Label {
          Text("On this device", tableName: "Browse")
        } icon: {
          Image(systemName: "checkmark.circle.fill")
        }
        .shadowFont(.subheadline)
        .foregroundStyle(ShadowColor.successText)
        .accessibilityIdentifier(BrowseAccessibilityID.novelOnDevice)
        if let openNovel = hooks.openNovel {
          Button {
            openNovel(entry.id)
          } label: {
            Text("Open in Library", tableName: "Browse").frame(maxWidth: .infinity)
          }
          .buttonStyle(.shadowFilled)
          .accessibilityIdentifier(BrowseAccessibilityID.novelOpen)
        }
        if let openReader = hooks.openReader { readFirstChapter(openReader) }
      } else if let activity = model.activity {
        UpdateProgressBar(activity: activity, identifier: BrowseAccessibilityID.novelProgress)
        Button(role: .cancel) {
          model.cancelDownload()
        } label: {
          Text("Cancel Download", tableName: "Browse")
        }
        .buttonStyle(.shadowBordered)
        .accessibilityIdentifier(BrowseAccessibilityID.novelCancel)
      } else {
        Button {
          model.startDownload()
        } label: {
          downloadLabel.frame(maxWidth: .infinity)
        }
        .buttonStyle(.shadowFilled)
        .accessibilityIdentifier(BrowseAccessibilityID.novelDownload)
        if let openReader = hooks.openReader { readFirstChapter(openReader) }
      }
      if let failure = model.downloadFailure {
        if model.addedButNotDownloaded {
          Text("“\(entry.title)” was added to your library but not downloaded.", tableName: "Browse")
            .shadowFont(.footnote)
            .foregroundStyle(ShadowColor.textSecondary)
            .accessibilityIdentifier(BrowseAccessibilityID.novelAddedNotDownloaded)
        }
        HStack(alignment: .firstTextBaseline, spacing: Spacing.space2) {
          failure.text.shadowFont(.footnote).foregroundStyle(ShadowColor.dangerText).accessibilityIdentifier(BrowseAccessibilityID.novelFailure)
          Spacer(minLength: 0)
          Button {
            model.startDownload()
          } label: {
            Text("Try Again", tableName: "Browse")
          }
          .buttonStyle(.shadowBordered)
          .controlSize(.small)
          .accessibilityIdentifier(BrowseAccessibilityID.novelRetry)
        }
      }
      Button {
        Task { await model.toggleFollow() }
      } label: {
        Label {
          model.isFollowed ? Text("Following", tableName: "Browse") : Text("Follow", tableName: "Browse")
        } icon: {
          Image(systemName: model.isFollowed ? "bell.fill" : "bell")
        }
        .frame(maxWidth: .infinity)
      }
      .buttonStyle(.shadowTinted)
      .disabled(model.isFollowing)
      .accessibilityIdentifier(BrowseAccessibilityID.novelFollow)
      Text("Following checks this novel for new chapters. Downloading keeps it on this device to read offline.", tableName: "Browse")
        .shadowFont(.footnote)
        .foregroundStyle(ShadowColor.textSecondary)
    }
  }

  private func readFirstChapter(_ open: @escaping (NovelID, ReadingAnchor?) -> Void) -> some View {
    Button {
      Task { await model.readFirstChapter(open: open) }
    } label: {
      Text("Read Chapter 1", tableName: "Browse").frame(maxWidth: .infinity)
    }
    .buttonStyle(.shadowTinted)
    .disabled(model.isDownloading)
    .accessibilityIdentifier(BrowseAccessibilityID.novelReadFirst)
  }

  @ViewBuilder
  private var report: some View {
    if let link = model.reportLink {
      Button(role: .destructive) {
        model.reporting = link
      } label: {
        Label {
          Text("Report This Novel", tableName: "Browse")
        } icon: {
          Image(systemName: "flag")
        }
      }
      .buttonStyle(.shadowPlain)
      .accessibilityIdentifier(BrowseAccessibilityID.novelReport)
    } else if let contact = model.contact, !contact.isEmpty {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        Text("To report this novel, contact the catalog’s operator:", tableName: "Browse")
        Text(verbatim: contact).textSelection(.enabled)
      }
      .shadowFont(.footnote)
      .foregroundStyle(ShadowColor.textSecondary)
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier(BrowseAccessibilityID.novelReportContact)
    }
  }

  private var downloadLabel: Text {
    if model.isInLibrary {
      guard let bytes = model.downloadBytes, bytes > 0 else { return Text("Download to This Device", tableName: "Browse") }
      return Text("Download to This Device · \(UpdatesText.bytes(bytes))", tableName: "Browse")
    }
    guard let bytes = model.downloadBytes, bytes > 0 else { return Text("Add to Library", tableName: "Browse") }
    return Text("Add to Library · \(UpdatesText.bytes(bytes))", tableName: "Browse")
  }
}
