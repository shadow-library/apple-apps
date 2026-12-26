import NovelForgeCore
import ShadowAppShell
import ShadowCore
import ShadowDesignSystem
import ShadowReading
import SwiftUI

struct VersionsView: View {
  let context: NovelContext
  let chapter: Int
  @Environment(ReaderModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var observer = ReadObserver<GenerationVersions>()
  @State private var generation = 0
  @State private var restoring: VersionRestore?
  @State private var isRestoring = false
  @State private var comparing: ComparePair?

  var body: some View {
    content
      .navigationTitle(Text("Versions of Chapter \(chapter)", tableName: "Reader"))
      .task(id: generation) {
        let store = context.store
        let locator = ChapterLocator(novel: context.novel, chapter: chapter)
        await observer.run { store.observe(GenerationVersions.self, locator) }
      }
      .shadowAlert(
        Text("Restore this version?", tableName: "Reader"), isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }), presenting: restoring
      ) { version in
        Button {
          Task { await restore(version) }
        } label: {
          Text("Restore", tableName: "Reader")
        }
        .shadowDialogDefaultAction()
        .accessibilityIdentifier(ChapterAccessibilityID.versionsRestoreConfirm)
        Button(role: .cancel) {
        } label: {
          Text("Cancel", tableName: "Reader")
        }
        .accessibilityIdentifier(ChapterAccessibilityID.versionsRestoreCancel)
      } message: { _ in
        Text("Your current text is kept as a version. The restored text needs approving again.", tableName: "Reader")
      }
      .toolbar { compareToolbar }
      .sheet(item: $comparing) { pair in
        CompareVersionsSheet(context: context, chapter: chapter, entries: pair.entries, older: pair.older, newer: pair.newer)
      }
      .shadowAlert(
        Text(verbatim: model.failure?.error.headline ?? ""), isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil } })
      ) {
        Button {
          model.failure = nil
        } label: {
          Text("OK", tableName: "Reader")
        }
      }
  }

  @ViewBuilder
  private var content: some View {
    switch observer.state {
    case .loading:
      ShadowLoading(Text("Loading the versions", tableName: "Reader"))
    case .failed(let error):
      ShadowContentUnavailable(Text("The versions could not be read", tableName: "Reader"), systemImage: "exclamationmark.triangle", message: error.text) {
        Button {
          generation += 1
        } label: {
          Text("Try Again", tableName: "Reader")
        }
      }
      .fillingSurface()
    case .loaded(let loaded):
      switch loaded.versions.state {
      case .missing:
        ShadowContentUnavailable(
          Text("Chapter not found", tableName: "Reader"), systemImage: "text.book.closed", message: Text("It has no draft, so there are no versions.", tableName: "Reader")
        )
        .fillingSurface()
      case .final:
        ShadowContentUnavailable(
          Text("This chapter is final", tableName: "Reader"), systemImage: "checkmark.seal", message: Text("A final chapter keeps no draft versions.", tableName: "Reader")
        )
        .fillingSurface()
      case .listed(let entries, let kept):
        list(entries, kept: kept, loaded: loaded)
      }
    }
  }

  private func list(_ entries: [VersionEntry], kept: ChapterText?, loaded: GenerationVersions) -> some View {
    let current = entries.first { $0.version.isCurrent }?.version.revision
    let groups = VersionGrouping.group(entries, tags: loaded.tags)
    return List {
      if loaded.generating {
        Text("This chapter is being written. Versions can be compared now and restored once it has finished.", tableName: "Generation").shadowFont(.footnote)
          .foregroundStyle(ShadowColor.textSecondary)
      }
      if let kept { keptRow(kept) }
      ForEach(groups) { group in
        groupHeader(group, isOnly: groups.count == 1).listRowSeparator(.hidden)
        ForEach(group.entries) { entry in row(entry, current: current, loaded: loaded, entries: entries) }
      }
    }
    .listStyle(.inset)
    .shadowScreen(.pushed)
  }

  /// A row, not a section header: a pinned header has no background and is drawn over the versions that scroll under it.
  private func groupHeader(_ group: VersionGroup, isOnly: Bool) -> some View {
    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.space1)) : AnyLayout(HStackLayout(spacing: Spacing.space2))
    return layout {
      switch group.kind {
      case .run(let number): Text("Run \(number)", tableName: "Generation")
      case .other: isOnly ? Text("All versions", tableName: "Generation") : Text("Not from a run", tableName: "Generation")
      }
      if !typeSize.isAccessibilitySize { Spacer(minLength: Spacing.space2) }
      Text("\(group.entries.count) versions", tableName: "Generation").monospacedDigit()
    }
    .shadowFont(.subheadline)
    .foregroundStyle(ShadowColor.textSecondary)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }

  private func keptRow(_ kept: ChapterText) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      HStack(spacing: Spacing.space3) {
        Text("Kept on this device (not synced)", tableName: "Reader").shadowFont(.headline).foregroundStyle(ShadowColor.warningText)
        Spacer()
        Text("\(ReadingWords.count(in: kept.body)) words", tableName: "Reader").shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary).monospacedDigit()
      }
      Text(verbatim: kept.body.split(whereSeparator: \.isWhitespace).prefix(40).joined(separator: " ")).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).lineLimit(
        3)
    }
    .padding(.vertical, Spacing.space1)
  }

  private func row(_ entry: VersionEntry, current: String?, loaded: GenerationVersions, entries: [VersionEntry]) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      Text(entry.version.created.date, format: .dateTime.day().month().year().hour().minute()).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
      ShadowFlowLayout {
        ChapterDisplay.source(entry.version.source?.known).foregroundStyle(ShadowColor.textSecondary)
        Text("\(entry.words) words", tableName: "Reader").foregroundStyle(ShadowColor.textSecondary).monospacedDigit()
        if entry.version.isCurrent { Text("Current", tableName: "Reader").foregroundStyle(ShadowColor.accentText) }
        if loaded.judged.contains(entry.version.revision) { Text("Judged", tableName: "Generation").foregroundStyle(ShadowColor.infoText) }
        if entry.version.isApproved { Text("Approved", tableName: "Reader").foregroundStyle(ShadowColor.successText) }
      }
      .shadowFont(.caption)
      if let title = ChapterDisplay.title(entry.title) { Text(verbatim: title).shadowFont(.subheadline).foregroundStyle(ShadowColor.textPrimary) }
      if !entry.excerpt.isEmpty {
        Text(verbatim: entry.excerpt).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).lineLimit(3)
      }
      if !entry.version.isCurrent, let current { actions(on: entry, current: current, canRestore: loaded.canRestore(entry), entries: entries) }
    }
    .padding(.vertical, Spacing.space1)
  }

  /// Each button has an explicit style: in a list row, automatic ones all fire on one tap anywhere in the row.
  private func actions(on entry: VersionEntry, current: String, canRestore: Bool, entries: [VersionEntry]) -> some View {
    ShadowFlowLayout {
      Button {
        comparing = ComparePair(entries: entries, older: entry.version.revision, newer: current)
      } label: {
        Text("Compare", tableName: "Generation")
      }
      .accessibilityIdentifier(ChapterAccessibilityID.versionsCompareRow(entry.version.revision))
      Button {
        restoring = VersionRestore(revision: entry.version.revision, current: current)
      } label: {
        Text("Restore…", tableName: "Reader")
      }
      .disabled(isRestoring || !canRestore)
      .accessibilityIdentifier(ChapterAccessibilityID.versionsRestoreRow(entry.version.revision))
    }
    .buttonStyle(.bordered)
    .tint(ShadowColor.accent)
  }

  private func restore(_ version: VersionRestore) async {
    isRestoring = true
    defer { isRestoring = false }
    guard await model.restore(revision: version.revision, in: chapter, current: version.current) else { return }
    dismiss()
  }

  @ToolbarContentBuilder
  private var compareToolbar: some ToolbarContent {
    ToolbarItem {
      Button {
        guard case .loaded(let loaded) = observer.state, case .listed(let entries, _) = loaded.versions.state, entries.count > 1 else { return }
        comparing = ComparePair(entries: entries, older: entries[1].version.revision, newer: entries[0].version.revision)
      } label: {
        Label(title: { Text("Compare Versions", tableName: "Generation") }, icon: { Image(systemName: "rectangle.split.2x1") })
      }
      .disabled(!canCompare)
      .shadowBarItem()
      .accessibilityIdentifier(ChapterAccessibilityID.versionsCompare)
    }
  }

  private var canCompare: Bool {
    guard case .loaded(let loaded) = observer.state, case .listed(let entries, _) = loaded.versions.state else { return false }
    return entries.count > 1
  }
}

struct ComparePair: Identifiable {
  let entries: [VersionEntry]
  let older: String
  let newer: String

  var id: String { older + "/" + newer }
}

private struct VersionRestore {
  let revision: String
  let current: String
}
