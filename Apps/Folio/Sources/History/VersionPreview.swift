import FolioCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// One version: the page as it was, or what is different now, with the ways to bring it back above it.
struct VersionPreview: View {
  @Bindable var model: HistoryModel
  let version: VersionSummary
  let isWide: Bool
  let today: CivilDate
  let actions: VersionActions
  let canRestore: Bool
  let isBusy: Bool

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space4) {
        notes
        if model.showsChanges { changes } else { page }
      }
      .frame(maxWidth: ShadowMetrics.readableWidth, alignment: .leading)
      .padding(Spacing.space5)
      .frame(maxWidth: .infinity)
    }
    .id(version.id)
    .background(ShadowColor.surfaceApp)
    .safeAreaBar(edge: .top, spacing: 0) { bar }
    #if os(iOS)
      .navigationTitle(Text(verbatim: version.name ?? HistoryWords.moment(version.date, today: today)))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        if !isWide {
          ToolbarItem(placement: .primaryAction) { menu.shadowBarItem() }
          ToolbarItem(placement: .confirmationAction) { restoreButton }
        }
      }
    #endif
  }

  private var bar: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      if isWide {
        HStack(alignment: .top, spacing: Spacing.space2) {
          heading
          Spacer(minLength: Spacing.space2)
          menu
          restoreButton.buttonStyle(.shadowFilled)
        }
      }
      ViewThatFits(in: .horizontal) {
        HStack(spacing: Spacing.space4) { options }
        VStack(alignment: .leading, spacing: Spacing.space2) { options }
      }
    }
    .padding(.horizontal, Spacing.space5)
    .padding(.vertical, Spacing.space3)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var heading: some View {
    VStack(alignment: .leading, spacing: Spacing.space05) {
      Text(verbatim: version.name ?? HistoryWords.moment(version.date, today: today)).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
      Text(verbatim: version.name == nil ? (HistoryWords.reason(of: version) ?? HistoryWords.size(of: version)) : HistoryWords.moment(version.date, today: today))
        .shadowFont(.footnote)
        .foregroundStyle(ShadowColor.textSecondary)
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }

  private var menu: some View {
    Menu {
      VersionMenu(version: version, actions: actions, canRestore: canRestore, includesRestore: false).shadowMenuContent()
    } label: {
      Label(title: { Text("More", tableName: "History") }, icon: { Image(systemName: "ellipsis") })
        .labelStyle(.iconOnly)
        .frame(minWidth: IconButton.side, minHeight: IconButton.side)
        .contentShape(Rectangle())
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .disabled(isBusy)
    .fixedSize()
    .accessibilityIdentifier(HistoryAccessibilityID.actions)
  }

  private var restoreButton: some View {
    Button {
      actions.restore(version)
    } label: {
      Text("Restore…", tableName: "History")
    }
    .disabled(!canRestore || isBusy)
    .accessibilityIdentifier(HistoryAccessibilityID.restore)
  }

  @ViewBuilder
  private var options: some View {
    Toggle(isOn: $model.showsChanges) { Text("Show Changes", tableName: "History") }
      #if os(macOS)
        .toggleStyle(.checkbox)
      #endif
      .fixedSize()
      .accessibilityIdentifier(HistoryAccessibilityID.showChanges)
    if model.showsChanges {
      HStack(spacing: Spacing.space1) {
        Text("Compared with", tableName: "History").foregroundStyle(ShadowColor.textSecondary).accessibilityHidden(true)
        Picker(selection: $model.comparison) {
          ForEach(HistoryModel.Comparison.allCases, id: \.self) { Text($0.title).tag($0) }
        } label: {
          Text("Compared with", tableName: "History")
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
        .accessibilityIdentifier(HistoryAccessibilityID.comparison)
      }
    }
  }

  @ViewBuilder
  private var notes: some View {
    if !canRestore {
      ShadowCallout(
        Text("This page is locked", tableName: "History"), message: Text("Unlock it to restore a version, or restore one as a copy.", tableName: "History"),
        systemImage: "lock", identifier: HistoryAccessibilityID.locked
      ) {}
    }
    if case .loaded(let detail) = model.detail, detail.summary.id == version.id {
      if !detail.missingFiles.isEmpty {
        ShadowCallout(
          Text("\(detail.missingFiles.count) files are not on this device", tableName: "History"),
          message: Text("They appear once another device that has them has synced.", tableName: "History"), intent: .warning, systemImage: "icloud.and.arrow.down",
          identifier: HistoryAccessibilityID.missingFiles
        ) {}
      }
      if detail.snapshot.skippedBlocks > 0 {
        ShadowCallout(
          Text("\(detail.snapshot.skippedBlocks) blocks can’t be shown", tableName: "History"),
          message: Text("A newer version of Shadow Folio made them. Update the app before you restore this version, or they are left out.", tableName: "History"),
          intent: .warning, identifier: HistoryAccessibilityID.skippedBlocks
        ) {}
      }
    }
  }

  @ViewBuilder
  private var page: some View {
    switch model.detail {
    case .loading: loading
    case .failed(let failure): failed(failure)
    case .loaded(let detail) where detail.summary.id != version.id: loading
    case .loaded(let detail): VersionPage(snapshot: detail.snapshot, values: model.values)
    }
  }

  @ViewBuilder
  private var changes: some View {
    if model.comparison == .before, model.previous(of: version.id) == nil {
      ShadowContentUnavailable(
        Text("No earlier version", tableName: "History"), systemImage: "clock.arrow.circlepath",
        message: Text("This is the oldest version of the page that is kept.", tableName: "History"), identifier: HistoryAccessibilityID.same
      ) {}
    } else {
      switch model.changes {
      case _ where !model.hasAnswer: loading
      case .loading: loading
      case .failed(let failure): failed(failure)
      case .loaded(let list) where list.isEmpty:
        ShadowContentUnavailable(
          Text("No changes", tableName: "History"), systemImage: "equal.circle",
          message: model.comparison == .now
            ? Text("The page now is as it was in this version.", tableName: "History") : Text("This version is as the one before it.", tableName: "History"),
          identifier: HistoryAccessibilityID.same
        ) {}
      case .loaded(let list): ChangeListView(list: list, isSinceVersion: model.comparison == .now)
      }
    }
  }

  private var loading: some View { ShadowLoading(Text("Loading the version", tableName: "History"), extent: .section) }

  private func failed(_ failure: PresentedError) -> some View {
    ShadowContentUnavailable(
      Text(verbatim: failure.headline), kind: .error, message: failure.detail.map { Text(verbatim: $0) }, identifier: HistoryAccessibilityID.previewFailed
    ) {
      Button {
        model.previewAttempts += 1
      } label: {
        Text("Try Again", tableName: "History")
      }
      .buttonStyle(.shadowBordered)
      .accessibilityIdentifier(HistoryAccessibilityID.previewTryAgain)
    }
  }
}

/// The page as a version has it.
private struct VersionPage: View {
  let snapshot: PageSnapshot
  let values: [CellChangeText]

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space4) {
      VStack(alignment: .leading, spacing: Spacing.space2) {
        HStack(spacing: Spacing.space3) {
          if snapshot.icon != nil { PageIconView(icon: snapshot.icon, variant: snapshot.variant.known ?? .page, side: Spacing.space8).accessibilityHidden(true) }
          Text(verbatim: HistoryWords.title(snapshot.title)).shadowFont(.title2).foregroundStyle(ShadowColor.textPrimary).accessibilityAddTraits(.isHeader)
        }
        if !snapshot.summary.isEmpty { Text(verbatim: snapshot.summary).shadowFont(.body).foregroundStyle(ShadowColor.textSecondary) }
      }
      if !values.isEmpty { properties }
      if let database = snapshot.database { VersionDatabase(content: database) }
      if snapshot.blocks.isEmpty {
        if snapshot.database == nil { Text("Nothing was written on the page yet.", tableName: "History").shadowFont(.body).foregroundStyle(ShadowColor.textSecondary) }
      } else {
        BlocksPreview(tree: snapshot.blocks)
      }
    }
  }

  private var properties: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      ForEach(values) { value in
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .firstTextBaseline, spacing: Spacing.space3) {
            name(of: value).frame(width: 140, alignment: .leading)
            words(of: value).frame(minWidth: 160, idealWidth: 160, maxWidth: .infinity, alignment: .leading)
          }
          VStack(alignment: .leading, spacing: Spacing.space05) {
            name(of: value)
            words(of: value)
          }
        }
        .accessibilityElement(children: .combine)
      }
    }
  }

  private func name(of value: CellChangeText) -> some View {
    Text(verbatim: value.name ?? "").shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
  }

  private func words(of value: CellChangeText) -> some View { Text(verbatim: value.after).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary) }
}

/// How a database was set up; its rows are pages with versions of their own.
private struct VersionDatabase: View {
  let content: DatabaseContent

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      names(Text("Properties", tableName: "History"), content.properties.sorted { $0.rank < $1.rank }.map(\.name))
      names(Text("Views", tableName: "History"), content.views.sorted { $0.rank < $1.rank }.map(\.name))
      Text("Rows are not part of a database’s version. Each one has versions of its own.", tableName: "History")
        .shadowFont(.footnote)
        .foregroundStyle(ShadowColor.textSecondary)
    }
  }

  @ViewBuilder
  private func names(_ title: Text, _ names: [String]) -> some View {
    if !names.isEmpty {
      VStack(alignment: .leading, spacing: Spacing.space05) {
        title.shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
        Text(verbatim: names.map(HistoryWords.title(_:)).formatted(.list(type: .and, width: .narrow))).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary)
      }
      .accessibilityElement(children: .combine)
    }
  }
}
