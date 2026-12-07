import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct StorageView: View {
  @State private var model: StorageModel

  init(context: StorageContext) {
    _model = State(initialValue: StorageModel(context: context))
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space6) {
        content
      }
      .padding(Spacing.space4)
      .frame(maxWidth: ShadowMetrics.readableWidth, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .navigationTitle(Text("Storage", tableName: "Storage"))
    .shadowScreen(.pushed)
    .disabled(model.isWorking)
    .task { await model.observe() }
    .confirmationDialog(
      Text("Remove this download?", tableName: "Storage"), isPresented: Binding(get: { model.removing != nil }, set: { if !$0 { model.removing = nil } }),
      titleVisibility: .visible, presenting: model.removing
    ) { entry in
      Button(role: .destructive) {
        Task { await model.removeDownload(entry) }
      } label: {
        Text("Remove Download", tableName: "Storage")
      }
      .accessibilityIdentifier(StorageAccessibilityID.removeConfirm)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Storage")
      }
      .accessibilityIdentifier(StorageAccessibilityID.removeCancel)
    } message: { entry in
      if entry.isOrphan {
        Text("“\(entry.title)” is no longer in your library. Removing it frees the space its text and images take on this device.", tableName: "Storage")
      } else {
        Text(
          "This removes the downloaded text and images of “\(entry.title)”. Your reading place and bookmarks are kept. You can download it again from its catalog, or import its file again.",
          tableName: "Storage")
      }
    }
    .confirmationDialog(
      Text("Offload finished novels?", tableName: "Storage"), isPresented: Binding(get: { model.offloading != nil }, set: { if !$0 { model.offloading = nil } }),
      titleVisibility: .visible, presenting: model.offloading
    ) { plan in
      Button(role: .destructive) {
        Task { await model.offload(plan) }
      } label: {
        Text("Offload \(plan.entries.count) Novels", tableName: "Storage")
      }
      .accessibilityIdentifier(StorageAccessibilityID.offloadConfirm)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Storage")
      }
      .accessibilityIdentifier(StorageAccessibilityID.offloadCancel)
    } message: { plan in
      Text(
        "This removes the downloaded text and images of these novels. Your reading place and bookmarks are kept. You can download them again from their catalogs, or import their files again.",
        tableName: "Storage")
    }
    .alert(
      Text(verbatim: model.failure?.headline ?? ""), isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.dismissFailure() } }), presenting: model.failure
    ) { _ in
      Button {
        model.dismissFailure()
      } label: {
        Text("OK", tableName: "Storage")
      }
      .accessibilityIdentifier(StorageAccessibilityID.alertOK)
    } message: { failure in
      if let detail = failure.detail { Text(verbatim: detail) }
    }
  }

  @ViewBuilder
  private var content: some View {
    switch model.summary.state {
    case .loading:
      ProgressView().frame(maxWidth: .infinity)
    case .failed(let error):
      ShadowContentUnavailable(Text("Storage couldn’t be measured", tableName: "Storage"), kind: .error, message: error.text, identifier: StorageAccessibilityID.failed)
    case .loaded(let summary):
      total(summary)
      if let notice = model.notice { noticeView(notice) }
      novels(summary)
      other(summary)
    }
  }

  private func total(_ summary: StorageSummary) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      Text(verbatim: StorageText.bytes(summary.totalBytes))
        .shadowFont(.largeTitle)
        .foregroundStyle(ShadowColor.textPrimary)
        .accessibilityIdentifier(StorageAccessibilityID.total)
      Text("Downloaded text and images on this device", tableName: "Storage")
        .shadowFont(.subheadline)
        .foregroundStyle(ShadowColor.textSecondary)
    }
    .accessibilityElement(children: .contain)
  }

  @ViewBuilder
  private func novels(_ summary: StorageSummary) -> some View {
    let entries = summary.onDevice
    if entries.isEmpty {
      ShadowContentUnavailable(
        Text("No downloads", tableName: "Storage"), systemImage: "internaldrive",
        message: Text("None of your novels has downloaded text.", tableName: "Storage"), identifier: StorageAccessibilityID.empty)
    } else {
      ShadowGroupedSection {
        ForEach(entries) { entry in
          row(entry)
          if entry.id != entries.last?.id { Divider() }
        }
      } header: {
        ShadowSectionHeader(Text("Novels, largest first", tableName: "Storage"))
      } footer: {
        Text("Removing a download never touches your place, status or bookmarks.", tableName: "Storage")
      }
    }
  }

  private func row(_ entry: StoredNovel) -> some View {
    ShadowListRow(
      title: Text(verbatim: entry.title), subtitle: subtitle(entry), value: Text(verbatim: StorageText.bytes(entry.bytes)),
      trailing: StorageButton(title: Text("Remove", tableName: "Storage"), identifier: StorageAccessibilityID.removeRow(entry.novel)) { model.removing = entry }
    )
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(StorageAccessibilityID.novelRow(entry.novel))
  }

  private func subtitle(_ entry: StoredNovel) -> Text {
    if entry.isOrphan { return Text("\(entry.chapterCount) chapters · not in your library", tableName: "Storage") }
    return entry.isFinished
      ? Text("\(entry.chapterCount) chapters · finished", tableName: "Storage") : Text("\(entry.chapterCount) chapters", tableName: "Storage")
  }

  private func noticeView(_ notice: StorageNotice) -> some View {
    let dismiss = ShadowCalloutDismiss(Text("Dismiss", tableName: "Storage")) { model.dismissNotice() }
    return Group {
      switch notice {
      case .freed(let bytes):
        ShadowCallout(
          Text("\(StorageText.bytes(bytes)) freed on this device", tableName: "Storage"), intent: .success, dismiss: dismiss,
          identifier: StorageAccessibilityID.noticeFreed)
      case .freedBySync:
        ShadowCallout(
          Text("Sync frees the space", tableName: "Storage"),
          message: Text(
            "This library has synced, so its files stay until sync removes them once your other devices no longer need them. That happens only while sync is on.",
            tableName: "Storage"), dismiss: dismiss, identifier: StorageAccessibilityID.noticeFreedBySync)
      case .freedLater:
        ShadowCallout(
          Text("The space is freed later", tableName: "Storage"),
          message: Text("A download or update was running. The files are removed the next time you open Storage.", tableName: "Storage"), dismiss: dismiss,
          identifier: StorageAccessibilityID.noticeFreedLater)
      }
    }
  }

  private func other(_ summary: StorageSummary) -> some View {
    ShadowGroupedSection {
      ShadowListRow(
        title: Text("Search index", tableName: "Storage"),
        subtitle: Text("Built from your downloads, so it’s safe to clear. Search finds less until it’s built again.", tableName: "Storage"),
        value: model.searchIndexBytes.map { Text(verbatim: StorageText.bytes($0)) },
        trailing: StorageButton(title: Text("Clear", tableName: "Storage"), identifier: StorageAccessibilityID.clearSearchIndex) {
          Task { await model.clearSearchIndex() }
        }
      )
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier(StorageAccessibilityID.searchIndexSize)
      if model.hasCoverCache {
        Divider()
        ShadowListRow(
          title: Text("Cover images", tableName: "Storage"), subtitle: Text("Drawn and resized covers, made again when needed.", tableName: "Storage"),
          value: model.coverBytes.map { Text(verbatim: StorageText.bytes($0)) },
          trailing: StorageButton(title: Text("Clear", tableName: "Storage"), identifier: StorageAccessibilityID.clearCoverCache) {
            Task { await model.clearCovers() }
          }
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(StorageAccessibilityID.coverCacheSize)
      }
      if !summary.finished.isEmpty {
        Divider()
        Button {
          model.offloading = model.offloadPlan()
        } label: {
          ShadowListRow(
            title: Text("Offload Finished Novels", tableName: "Storage"),
            subtitle: Text("\(StorageText.bytes(summary.finishedBytes)) downloaded in finished novels", tableName: "Storage"), accessory: .chevron)
        }
        .buttonStyle(.shadowRow)
        .accessibilityIdentifier(StorageAccessibilityID.offload)
      }
    } header: {
      ShadowSectionHeader(Text("Other", tableName: "Storage"))
    }
  }
}

private struct StorageButton: View {
  let title: Text
  let identifier: String
  let action: () -> Void

  var body: some View {
    Button(action: action) { title }
      .buttonStyle(.shadowBordered)
      .controlSize(.small)
      .accessibilityIdentifier(identifier)
  }
}
