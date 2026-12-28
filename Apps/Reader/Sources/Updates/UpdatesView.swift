import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct UpdatesView: View {
  @Bindable var model: UpdatesModel
  var openNovel: ((NovelID) -> Void)?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        status
        content
        Text(
          "Novels you follow are checked when you open the app: once a day, and again within hours when a catalog couldn’t be reached. A check fetches each catalog’s list of changes and the details of the novels you follow there. New chapters download when you update, or by themselves if you turned that on in Settings.",
          tableName: "Updates"
        )
        .shadowFont(.footnote)
        .foregroundStyle(ShadowColor.textSecondary)
        .accessibilityIdentifier(UpdatesAccessibilityID.footnote)
      }
      .padding(.horizontal, Spacing.space4)
      .padding(.top, Spacing.space4)
      .padding(.bottom, Spacing.space6)
      .frame(maxWidth: ShadowMetrics.readableWidth, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .navigationTitle(Text("Updates", tableName: "Updates"))
    .shadowScreen(.pushed)
    .refreshable { await model.check() }
    .toolbar { toolbar }
    .task { await model.observe() }
    .sheet(item: $model.review) { review in
      NavigationStack {
        UpdateSheet(review: review, confirm: { model.confirm(review) }, cancel: { model.review = nil })
      }
    }
    .shadowAlert(
      Text("Replace your copy of this novel?", tableName: "Updates"),
      isPresented: Binding(get: { model.replacing != nil }, set: { if !$0 { model.replacing = nil } }), presenting: model.replacing
    ) { item in
      Button {
        Task { await model.prepareReview(of: item) }
      } label: {
        Text("Review Replacement", tableName: "Updates")
      }
      .accessibilityIdentifier(UpdatesAccessibilityID.replaceConfirm)
      Button(role: .cancel) {
      } label: {
        Text("Keep My Copy", tableName: "Updates")
      }
      .accessibilityIdentifier(UpdatesAccessibilityID.replaceCancel)
    } message: { item in
      Text(
        "Your copy of “\(item.title)” isn’t one this catalog published, perhaps because you imported it from a file. Replacing it brings in the catalog’s chapters; your place and bookmarks are kept.",
        tableName: "Updates")
    }
    .shadowAlert(
      Text("Stop following this novel?", tableName: "Updates"),
      isPresented: Binding(get: { model.unfollowing != nil }, set: { if !$0 { model.unfollowing = nil } }), presenting: model.unfollowing
    ) { item in
      Button {
        Task { await model.unfollow(item) }
      } label: {
        Text("Unfollow", tableName: "Updates")
      }
      .accessibilityIdentifier(UpdatesAccessibilityID.unfollowConfirm)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Updates")
      }
      .accessibilityIdentifier(UpdatesAccessibilityID.unfollowCancel)
    } message: { item in
      Text("“\(item.title)” stays in your library with its chapters; it just isn’t checked for updates anymore.", tableName: "Updates")
    }
    .shadowAlert(
      Text(verbatim: model.failure?.headline ?? ""), isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil } }),
      presenting: model.failure
    ) { _ in
      Button {
        model.failure = nil
      } label: {
        Text("OK", tableName: "Updates")
      }
      .accessibilityIdentifier(UpdatesAccessibilityID.alertOK)
    } message: { failure in
      if let detail = failure.detail { Text(verbatim: detail) }
    }
  }

  @ViewBuilder
  private var status: some View {
    if model.isChecking {
      HStack(spacing: Spacing.space2) {
        ProgressView().controlSize(.small)
        Text("Checking for updates…", tableName: "Updates").shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
      }
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier(UpdatesAccessibilityID.checking)
    } else if let checked = model.lastChecked {
      Text("Last checked \(Text(checked, format: .relative(presentation: .named)))", tableName: "Updates")
        .shadowFont(.subheadline)
        .foregroundStyle(ShadowColor.textSecondary)
        .accessibilityIdentifier(UpdatesAccessibilityID.lastChecked)
    }
    if let failure = model.checkFailure {
      ShadowCallout(
        Text("The check didn’t finish", tableName: "Updates"), message: failure.text, intent: .warning,
        dismiss: ShadowCalloutDismiss(Text("Dismiss", tableName: "Updates"), action: model.dismissCheckFailure), identifier: UpdatesAccessibilityID.checkFailed)
    }
    ForEach(model.failingSources) { source in
      ShadowCallout(
        Text("\(source.name) couldn’t be checked", tableName: "Updates"), message: sourceMessage(source), intent: .warning, systemImage: "wifi.exclamationmark",
        identifier: UpdatesAccessibilityID.sourceFailure(source.source))
    }
  }

  private func sourceMessage(_ source: UpdatesListSource) -> Text {
    let code = source.failureCode ?? ""
    if let advice = UpdateErrors.advice(forCode: code) { return Text(verbatim: advice) }
    guard let retry = source.retryAfter else { return Text("Pull down to try again. Code: \(code)", tableName: "Updates") }
    return Text("It’s tried again \(Text(retry, format: .relative(presentation: .named))). Code: \(code)", tableName: "Updates")
  }

  @ViewBuilder
  private var content: some View {
    switch model.list.state {
    case .loading:
      ProgressView().frame(maxWidth: .infinity, minHeight: 160).accessibilityIdentifier(UpdatesAccessibilityID.loading)
    case .failed(let error):
      ShadowContentUnavailable(Text("Updates couldn’t be read", tableName: "Updates"), kind: .error, message: error.text, identifier: UpdatesAccessibilityID.failed) {
        Button {
          model.retryList()
        } label: {
          Text("Try Again", tableName: "Updates")
        }
        .accessibilityIdentifier(UpdatesAccessibilityID.retryList)
      }
    case .loaded(let list):
      if list.items.isEmpty {
        ShadowContentUnavailable(
          Text("No followed novels", tableName: "Updates"), systemImage: "bell",
          message: Text("Follow a novel from its page or a catalog, and its new chapters show up here.", tableName: "Updates"),
          identifier: UpdatesAccessibilityID.empty)
      } else {
        ForEach(model.groups) { group in
          ShadowGroupedSection {
            ForEach(group.items) { item in
              UpdatesRow(item: item, model: model, openNovel: openNovel)
              if item.id != group.items.last?.id { Divider() }
            }
          } header: {
            ShadowSectionHeader(UpdatesSectionText.title(group.section))
              .accessibilityIdentifier(UpdatesAccessibilityID.section(group.section.rawValue))
          } footer: {
            if let footer = UpdatesSectionText.footer(group.section) { footer }
          }
        }
      }
    }
  }

  @ToolbarContentBuilder
  private var toolbar: some ToolbarContent {
    ToolbarItem(placement: .primaryAction) {
      if model.isRunning {
        Button(role: .cancel) {
          model.cancel()
        } label: {
          Text("Cancel Updates", tableName: "Updates")
        }
        .shadowBarItem()
        .accessibilityIdentifier(UpdatesAccessibilityID.cancelAll)
      } else {
        Button {
          model.updateAll()
        } label: {
          Text("Update All", tableName: "Updates")
        }
        .shadowBarItem()
        .disabled(!model.canUpdateAll)
        .accessibilityIdentifier(UpdatesAccessibilityID.updateAll)
      }
    }
    ToolbarItem(placement: .primaryAction) {
      Button {
        Task { await model.check() }
      } label: {
        Label {
          Text("Check for Updates", tableName: "Updates")
        } icon: {
          Image(systemName: "arrow.clockwise")
        }
      }
      .keyboardShortcut("r", modifiers: .command)
      .shadowBarItem()
      .disabled(model.isChecking)
      .accessibilityIdentifier(UpdatesAccessibilityID.checkNow)
    }
  }
}

enum UpdatesSectionText {
  static func title(_ section: UpdatesSection) -> Text {
    switch section {
    case .available: Text("Followed novels with changes", tableName: "Updates")
    case .notDownloaded: Text("Not on this device", tableName: "Updates")
    case .notChecked: Text("Not checked yet", tableName: "Updates")
    case .localRevision: Text("Your own copy", tableName: "Updates")
    case .tooLarge: Text("Too large to download", tableName: "Updates")
    case .notInCatalog: Text("No longer in the catalog", tableName: "Updates")
    case .sourceRemoved: Text("Catalog removed", tableName: "Updates")
    case .upToDate: Text("Up to date", tableName: "Updates")
    }
  }

  static func footer(_ section: UpdatesSection) -> Text? {
    switch section {
    case .available: Text("Sizes are what downloads. Your place, bookmarks and status are kept.", tableName: "Updates")
    case .notDownloaded: Text("You follow these novels, but their chapters aren’t stored on this device.", tableName: "Updates")
    case .notChecked: Text("These are compared with their catalog at the next check.", tableName: "Updates")
    case .localRevision:
      Text("These copies weren’t published by their catalog, for example because you imported a file. They’re never replaced without asking.", tableName: "Updates")
    case .tooLarge: Text("An update larger than your library keeps is never downloaded.", tableName: "Updates")
    case .notInCatalog: Text("You keep every chapter you have. Unfollow to stop checking.", tableName: "Updates")
    case .sourceRemoved: Text("The catalog these came from was removed. You keep every chapter you have.", tableName: "Updates")
    case .upToDate: nil
    }
  }
}

private struct UpdatesRow: View {
  let item: UpdatesListItem
  let model: UpdatesModel
  let openNovel: ((NovelID) -> Void)?
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      HStack(alignment: .top, spacing: Spacing.space3) {
        CoverView(request: model.coverRequest(for: item), cornerRadius: Radius.sm).frame(width: 44)
        VStack(alignment: .leading, spacing: Spacing.space05) {
          title
          UpdateStateText.summary(item)
            .shadowFont(.subheadline)
            .foregroundStyle(ShadowColor.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(UpdatesAccessibilityID.state(novel: item.novel.text))
        }
        Spacer(minLength: 0)
        if !dynamicTypeSize.isAccessibilitySize { action }
      }
      if dynamicTypeSize.isAccessibilitySize { action }
      if let activity = model.activity(of: item) { UpdateProgressBar(activity: activity, identifier: UpdatesAccessibilityID.progress(novel: item.novel.text)) }
      if let failure = model.failures[item.novel] {
        failureLine(failure.text)
      } else if let failure = item.failure, model.activity(of: item) == nil {
        failureLine(Text("The last attempt failed. Code: \(failure.code)", tableName: "Updates"))
      }
    }
    .padding(.horizontal, Spacing.space4)
    .padding(.vertical, Spacing.space3)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(UpdatesAccessibilityID.novelRow(novel: item.novel.text))
  }

  @ViewBuilder
  private var title: some View {
    if let openNovel {
      Button {
        openNovel(item.novel)
      } label: {
        Text(verbatim: item.title).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary).multilineTextAlignment(.leading)
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier(UpdatesAccessibilityID.open(novel: item.novel.text))
    } else {
      Text(verbatim: item.title).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
    }
  }

  private func failureLine(_ text: Text) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.space2) {
      Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(ShadowColor.warningText).accessibilityHidden(true)
      text.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      Spacer(minLength: 0)
      if model.activity(of: item) == nil, !model.isQueued(item.novel), UpdateRowAction(item.state) != .unfollow {
        Button {
          model.retry(item.novel)
        } label: {
          Text("Try Again", tableName: "Updates")
        }
        .buttonStyle(.shadowBordered)
        .controlSize(.small)
        .accessibilityIdentifier(UpdatesAccessibilityID.retry(novel: item.novel.text))
      }
    }
    .accessibilityIdentifier(UpdatesAccessibilityID.failure(novel: item.novel.text))
  }

  @ViewBuilder
  private var action: some View {
    if model.isQueued(item.novel) || model.activity(of: item) != nil {
      if model.running != item.novel, model.activity(of: item) == nil {
        Text("Waiting", tableName: "Updates").shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
      }
    } else {
      switch UpdateRowAction(item.state) {
      case .update where model.failures[item.novel] != nil || item.failure != nil:
        EmptyView()
      case .update:
        rowButton(Text("Update", tableName: "Updates"), identifier: UpdatesAccessibilityID.update(novel: item.novel.text)) { model.update(item) }
      case .download:
        rowButton(Text("Download", tableName: "Updates"), identifier: UpdatesAccessibilityID.download(novel: item.novel.text)) {
          Task { await model.prepareReview(of: item) }
        }
        .disabled(model.planning != nil)
      case .replace:
        rowButton(Text("Replace", tableName: "Updates"), identifier: UpdatesAccessibilityID.replace(novel: item.novel.text)) { model.replacing = item }
          .disabled(model.planning != nil)
      case .unfollow:
        rowButton(Text("Unfollow", tableName: "Updates"), identifier: UpdatesAccessibilityID.unfollow(novel: item.novel.text)) { model.unfollowing = item }
      case .none:
        EmptyView()
      }
    }
  }

  private func rowButton(_ title: Text, identifier: String, action: @escaping () -> Void) -> some View {
    Button(action: action) { title }
      .buttonStyle(.shadowTinted)
      .controlSize(.small)
      .accessibilityIdentifier(identifier)
  }
}

struct UpdateProgressBar: View {
  let activity: UpdateActivity
  let identifier: String

  var body: some View {
    Group {
      if let fraction = UpdatesText.fraction(activity) {
        ProgressView(value: fraction) { label }
      } else {
        ProgressView { label }
      }
    }
    .progressViewStyle(.shadowLinear)
    .accessibilityIdentifier(identifier)
  }

  private var label: some View {
    Group {
      switch activity {
      case .preparing: Text("Preparing…", tableName: "Updates")
      case .downloading(let received, let total):
        Text("Downloading \(UpdatesText.bytes(received)) of \(UpdatesText.bytes(total))", tableName: "Updates")
      case .applying: Text("Storing chapters…", tableName: "Updates")
      }
    }
    .shadowFont(.caption)
    .foregroundStyle(ShadowColor.textSecondary)
  }
}

enum UpdateStateText {
  static func summary(_ item: UpdatesListItem) -> Text {
    switch item.state {
    case .available(let update), .tooLarge(let update, _):
      if case .tooLarge(_, let limit) = item.state { return limitText(limit) }
      return Text(verbatim: changes(of: update).joined(separator: " · "))
    case .updating:
      return Text("Updating", tableName: "Updates")
    case .notDownloaded:
      return Text("Not on this device yet", tableName: "Updates")
    case .notChecked:
      return Text("Compared with its catalog at the next check", tableName: "Updates")
    case .localRevision:
      return Text("Your copy isn’t one this catalog published", tableName: "Updates")
    case .notInCatalog:
      return Text("The catalog doesn’t list it anymore", tableName: "Updates")
    case .sourceRemoved:
      return Text("Its catalog was removed from your library", tableName: "Updates")
    case .upToDate:
      guard let checked = item.lastCheckedAt else { return Text("Up to date", tableName: "Updates") }
      return Text("Checked \(Text(checked, format: .relative(presentation: .named)))", tableName: "Updates")
    }
  }

  static func changes(of update: AvailableUpdate) -> [String] {
    var parts = [String]()
    if update.isFirstDownload {
      parts.append(String(localized: "\(update.newChapters.count) chapters", table: "Updates"))
    } else {
      if !update.newChapters.isEmpty { parts.append(String(localized: "\(update.newChapters.count) new", table: "Updates")) }
      if !update.revisedChapters.isEmpty { parts.append(String(localized: "\(update.revisedChapters.count) revised", table: "Updates")) }
      if !update.removedChapters.isEmpty { parts.append(String(localized: "\(update.removedChapters.count) no longer in source", table: "Updates")) }
      if parts.isEmpty { parts.append(String(localized: "Details changed", table: "Updates")) }
    }
    parts.append(update.bytesToDownload > 0 ? UpdatesText.bytes(update.bytesToDownload) : String(localized: "nothing to download", table: "Updates"))
    return parts
  }

  static func limitText(_ limit: UpdateLimit) -> Text {
    switch limit {
    case .chapters(let count, let limit):
      Text("It lists \(count) chapters, more than the \(limit) a library keeps", tableName: "Updates")
    case .chapterBytes(_, let bytes, let limit):
      Text("A chapter is \(UpdatesText.bytes(bytes)), more than the \(UpdatesText.bytes(limit)) a library keeps", tableName: "Updates")
    case .images(let count, let limit):
      Text("It lists \(count) images, more than the \(limit) a library keeps", tableName: "Updates")
    case .imageBytes(let bytes, let limit):
      Text("An image is \(UpdatesText.bytes(bytes)), more than the \(UpdatesText.bytes(limit)) a library keeps", tableName: "Updates")
    case .totalBytes(let bytes, let limit):
      Text("The update is \(UpdatesText.bytes(bytes)), more than the \(UpdatesText.bytes(limit)) one download may bring", tableName: "Updates")
    }
  }
}
