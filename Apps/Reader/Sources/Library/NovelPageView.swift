import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct NovelPageView: View {
  let hooks: LibraryHooks
  @State private var model: NovelPageModel
  @State private var isTitleShown = true
  @Environment(\.dismiss) private var dismiss

  init(novel: NovelID, context: LibraryContext, hooks: LibraryHooks) {
    self.hooks = hooks
    _model = State(initialValue: NovelPageModel(novel: novel, context: context))
  }

  var body: some View {
    Group {
      if model.isMissing {
        ShadowContentUnavailable(
          Text("Not in your library", tableName: "Library"), systemImage: "books.vertical",
          message: Text("This novel was removed from your library, perhaps on another device.", tableName: "Library"), identifier: LibraryAccessibilityID.novelMissing)
      } else if let item = model.item {
        page(item)
      } else if case .failed(let error) = model.detail.state {
        ShadowContentUnavailable(Text("This novel couldn’t be read", tableName: "Library"), kind: .error, message: error.text, identifier: LibraryAccessibilityID.novelMissing)
      } else {
        ProgressView().accessibilityIdentifier(LibraryAccessibilityID.novelLoading)
      }
    }
    .navigationTitle(Text(verbatim: model.item?.work.title ?? ""))
    .hidesBarTitle(while: isTitleShown)
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .shadowScreen(.pushed)
    .task { await model.observe() }
    .task(id: model.contentKey) { await model.loadOffers() }
    .task(id: model.item?.work.source) { await model.loadGenres() }
    .toolbar { toolbar }
    .removesFromLibrary($model.removing) { _ in
      await model.remove()
      if model.failure == nil { dismiss() }
    }
    .shadowAlert(
      Text("Remove this download?", tableName: "Library"),
      isPresented: Binding(get: { model.removingDownload != nil }, set: { if !$0 { model.removingDownload = nil } }), presenting: model.removingDownload
    ) { _ in
      Button(role: .destructive) {
        Task { await model.removeDownload() }
      } label: {
        Text("Remove Download", tableName: "Library")
      }
      .accessibilityIdentifier(LibraryAccessibilityID.removeDownloadConfirm)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Library")
      }
      .accessibilityIdentifier(LibraryAccessibilityID.removeDownloadCancel)
    } message: { item in
      Text(
        "This removes the downloaded text and images of “\(item.work.title)”. Your reading place and bookmarks are kept. You can download it again from its catalog, or import its file again.",
        tableName: "Library")
    }
    .libraryFailureAlert($model.failure)
  }

  @ToolbarContentBuilder
  private var toolbar: some ToolbarContent {
    if let item = model.item {
      ToolbarItem(placement: .primaryAction) {
        Menu {
          LibraryItemMenu(
            item: item, shelves: model.shelves.state.value?.shelves ?? [], setStatus: { await model.setStatus($0) }, toggle: { await model.toggle($0) },
            removeDownload: item.isOnDevice ? { model.removingDownload = item } : nil, remove: { model.removing = item })
        } label: {
          Label {
            Text("More", tableName: "Library")
          } icon: {
            Image(systemName: "ellipsis")
          }
        }
        .shadowBarItem()
        .accessibilityIdentifier(LibraryAccessibilityID.novelMenu)
      }
    }
  }

  private func page(_ item: LibraryEntry) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        NovelHeader(item: item, resume: model.resume, open: hooks.openReader, isTitleShown: $isTitleShown)
        if let banner = hooks.updateBanner { banner(item.work.novel) }
        if !item.isOnDevice { NovelGhost(model: model) }
        Picker(selection: $model.section) {
          ForEach(model.sections) { section in NovelPageText.section(section).tag(section) }
        } label: {
          Text("Section", tableName: "Library")
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityIdentifier(LibraryAccessibilityID.novelSection)
        section(item)
      }
      .padding(.horizontal, Spacing.space4)
      .padding(.bottom, Spacing.space6)
      .frame(maxWidth: ShadowMetrics.readableWidth)
      .frame(maxWidth: .infinity)
    }
    .background(alignment: .top) { NovelBackdrop(item: item) }
  }

  @ViewBuilder
  private func section(_ item: LibraryEntry) -> some View {
    switch model.section {
    case .chapters: NovelChapters(model: model, open: hooks.openReader)
    case .details: NovelDetails(model: model, item: item)
    case .gallery: NovelGalleryView(model: model)
    case .wiki:
      if let listing = model.content.value??.listing, let place = model.wikiPlace { NovelWikiView(listing: listing, place: place, content: model.context.content) }
    case .notes: NovelNotes(model: model, open: hooks.openReader)
    }
  }
}

enum NovelPageText {
  static func section(_ section: NovelSection) -> Text {
    switch section {
    case .chapters: Text("Chapters", tableName: "Library")
    case .details: Text("Details", tableName: "Library")
    case .gallery: Text("Gallery", tableName: "Library")
    case .wiki: Text("Wiki", tableName: "Library")
    case .notes: Text("Notes", tableName: "Library")
    }
  }

  static func change(_ change: ChapterMarkChange) -> Text {
    switch change {
    case .updated: Text("New or revised", tableName: "Library")
    case .noLongerInSource: Text("No longer in source", tableName: "Library")
    }
  }

  static func state(_ state: ChapterReadState) -> Text {
    switch state {
    case .read: Text("Read", tableName: "Library")
    case .current: Text("Current chapter", tableName: "Library")
    case .unread: Text("Unread", tableName: "Library")
    }
  }
}

private struct NovelBackdrop: View {
  let item: LibraryEntry

  var body: some View {
    Color.clear
      .frame(maxWidth: .infinity)
      .frame(height: 360)
      .overlay { CoverView(request: CoverRequest(item: item), cornerRadius: 0).aspectRatio(CoverAspect.ratio, contentMode: .fill) }
      .clipped()
      .blur(radius: 40, opaque: true)
      .opacity(0.45)
      .overlay { LinearGradient(colors: [.clear, ShadowColor.surfaceApp], startPoint: .top, endPoint: .bottom) }
      .ignoresSafeArea(edges: .top)
      .accessibilityHidden(true)
  }
}

private struct NovelHeader: View {
  let item: LibraryEntry
  let resume: NovelResume?
  let open: (NovelID, ReadingAnchor?) -> Void
  @Binding var isTitleShown: Bool
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.space4)) : AnyLayout(HStackLayout(alignment: .bottom, spacing: Spacing.space4))
    VStack(alignment: .leading, spacing: Spacing.space4) {
      layout {
        CoverView(request: CoverRequest(item: item), badges: CoverBadges(item: item)).frame(width: 128)
        VStack(alignment: .leading, spacing: Spacing.space1) {
          Text(verbatim: item.work.title)
            .shadowFont(.title2)
            .foregroundStyle(ShadowColor.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .tracksPageTitle($isTitleShown)
          if let author = item.work.author {
            Text(verbatim: author).shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
          }
          pills
        }
      }
      continueButton
    }
    .padding(.top, Spacing.space4)
  }

  @ViewBuilder
  private var pills: some View {
    ShadowFlowLayout {
      if let publication = item.work.publicationStatus?.known {
        ShadowBadge(LibraryText.publication(publication), intent: publication == .completed ? .success : .neutral)
          .accessibilityIdentifier(LibraryAccessibilityID.novelPublication)
      }
      if let status = item.status?.known {
        ShadowBadge(LibraryText.status(status), intent: .accent)
      }
    }
  }

  @ViewBuilder
  private var continueButton: some View {
    if item.isOnDevice, let resume {
      Button {
        open(item.work.novel, resume.anchor)
      } label: {
        Group {
          switch resume {
          case .resume: Text("Continue", tableName: "Library")
          case .start: Text("Start Reading", tableName: "Library")
          }
        }
        .frame(maxWidth: .infinity, minHeight: ShadowMetrics.controlTouchLg - Spacing.space4)
      }
      .buttonStyle(.shadowFilled)
      .controlSize(.large)
      .accessibilityIdentifier(isResume(resume) ? LibraryAccessibilityID.novelContinue : LibraryAccessibilityID.novelStart)
    }
  }

  private func isResume(_ resume: NovelResume) -> Bool {
    if case .resume = resume { return true }
    return false
  }
}

private struct NovelGhost: View {
  let model: NovelPageModel

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      if model.canDownload {
        ShadowCallout(
          Text("Not on this device", tableName: "Library"),
          message: Text("Your place and bookmarks are here, but the chapters aren’t stored on this device yet.", tableName: "Library"), intent: .info,
          systemImage: "icloud.and.arrow.down", identifier: LibraryAccessibilityID.ghostDownloadHeading)
      } else {
        ShadowCallout(
          Text("Not on this device", tableName: "Library"),
          message: Text("Import the novel’s file on this device to read it here.", tableName: "Library"), intent: .info, systemImage: "doc",
          identifier: LibraryAccessibilityID.ghostDownloadHeading)
      }
      ForEach(model.offers) { offer in
        Button {
          Task { await model.fetch(offer) }
        } label: {
          HStack(spacing: Spacing.space3) {
            VStack(alignment: .leading, spacing: Spacing.space05) {
              Text("Download from \(offer.name)", tableName: "Library").shadowFont(.body)
              if let detail = offer.detail { Text(verbatim: detail).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary) }
            }
            Spacer(minLength: 0)
            if model.fetching == offer {
              ProgressView().controlSize(.small).accessibilityIdentifier(LibraryAccessibilityID.ghostFetching)
            }
          }
          .frame(maxWidth: .infinity, minHeight: ShadowMetrics.tapTarget, alignment: .leading)
        }
        .buttonStyle(.shadowTinted)
        .disabled(model.fetching != nil)
        .accessibilityIdentifier(LibraryAccessibilityID.offerRow(offer.id))
      }
      Button {
        model.context.importer.choose()
      } label: {
        Text("Import a File", tableName: "Library").frame(maxWidth: .infinity, minHeight: ShadowMetrics.tapTarget)
      }
      .buttonStyle(.shadowBordered)
      .accessibilityIdentifier(LibraryAccessibilityID.ghostImport)
    }
  }
}

private struct NovelChapters: View {
  let model: NovelPageModel
  let open: (NovelID, ReadingAnchor?) -> Void
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    switch model.content {
    case .loading:
      ProgressView().frame(maxWidth: .infinity)
    case .failed(let error):
      ShadowContentUnavailable(
        Text("The chapters couldn’t be read", tableName: "Library"), kind: .error, message: error.text, identifier: LibraryAccessibilityID.novelContentFailed)
    case .loaded(nil) where model.canDownload:
      ShadowContentUnavailable(
        Text("No chapters on this device", tableName: "Library"), systemImage: "icloud",
        message: Text("Download the novel to see its chapters.", tableName: "Library"), identifier: LibraryAccessibilityID.novelNoChapters)
    case .loaded(nil):
      ShadowContentUnavailable(
        Text("No chapters on this device", tableName: "Library"), systemImage: "doc",
        message: Text("Import the novel’s file on this device to read it here.", tableName: "Library"), identifier: LibraryAccessibilityID.novelNoChapters)
    case .loaded(.some):
      let marks = model.marks
      if marks.isEmpty {
        ShadowContentUnavailable(Text("No chapters yet", tableName: "Library"), systemImage: "text.book.closed", identifier: LibraryAccessibilityID.novelNoChapters)
      } else {
        ShadowGroupedSection {
          LazyVStack(spacing: 0) {
            ForEach(marks) { mark in
              row(mark)
              if mark.id != marks.last?.id { Divider() }
            }
          }
        }
      }
    }
  }

  private func row(_ mark: ChapterMark) -> some View {
    Button {
      open(model.novel, model.anchor(for: mark))
    } label: {
      HStack(spacing: Spacing.space3) {
        dot(mark.state)
        titleLayout {
          Text("\(mark.chapter.record.number). \(mark.chapter.record.title)", tableName: "Library")
            .shadowFont(.body)
            .foregroundStyle(mark.state == .read ? ShadowColor.textSecondary : ShadowColor.textPrimary)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
          if let change = mark.change {
            ShadowBadge(NovelPageText.change(change), intent: change == .noLongerInSource ? .warning : .accent)
          }
        }
      }
      .padding(.horizontal, Spacing.space4)
      .padding(.vertical, Spacing.space2)
      .frame(maxWidth: .infinity, minHeight: ShadowMetrics.tapTarget, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.shadowRow)
    .accessibilityLabel(label(mark))
    .accessibilityIdentifier(LibraryAccessibilityID.chapterRow(mark.id))
  }

  private var titleLayout: AnyLayout {
    dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.space1)) : AnyLayout(HStackLayout(spacing: Spacing.space3))
  }

  private func label(_ mark: ChapterMark) -> Text {
    let title = Text("\(mark.chapter.record.number). \(mark.chapter.record.title)", tableName: "Library")
    let state = NovelPageText.state(mark.state)
    guard let change = mark.change else { return Text("\(title), \(state)", tableName: "Library") }
    return Text("\(title), \(state), \(NovelPageText.change(change))", tableName: "Library")
  }

  private func dot(_ state: ChapterReadState) -> some View {
    Group {
      switch state {
      case .read: Image(systemName: "checkmark.circle.fill").foregroundStyle(ShadowColor.textTertiary)
      case .current: Image(systemName: "circle.inset.filled").foregroundStyle(ShadowColor.accentText)
      case .unread: Image(systemName: "circle").foregroundStyle(ShadowColor.borderStrong)
      }
    }
    .shadowFont(.footnote)
    .accessibilityHidden(true)
  }
}

private struct NovelDetails: View {
  let model: NovelPageModel
  let item: LibraryEntry
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space5) {
      ShadowGroupedSection {
        statusRow
        Divider()
        ratingRow
        Divider()
        Toggle(isOn: Binding(get: { item.work.followed }, set: { followed in Task { await model.setFollowed(followed) } })) {
          VStack(alignment: .leading, spacing: Spacing.space05) {
            Text("Follow updates", tableName: "Library").shadowFont(.body)
            followCaption.shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
          }
        }
        .disabled(!model.canFollow)
        .padding(.horizontal, Spacing.space4)
        .padding(.vertical, Spacing.space2)
        .frame(minHeight: ShadowMetrics.tapTarget)
        .accessibilityIdentifier(LibraryAccessibilityID.novelFollow)
      } header: {
        ShadowSectionHeader(Text("Your reading", tableName: "Library"))
      }
      if let shelves = model.shelves.state.value?.shelves, !shelves.isEmpty {
        ShadowGroupedSection {
          FlowingTags(shelves: shelves, item: item, model: model).padding(Spacing.space4)
        } header: {
          ShadowSectionHeader(Text("Shelves", tableName: "Library"))
        }
      }
      NovelLabels(genres: model.genres, tags: item.work.tags)
      ShadowGroupedSection {
        ShadowListRow(title: Text("Chapters", tableName: "Library"), value: Text(item.work.chapterCount, format: .number))
        if let planned = item.work.plannedChapters {
          Divider()
          ShadowListRow(title: Text("Planned chapters", tableName: "Library"), value: Text(planned, format: .number))
        }
        if let bytes = model.content.value??.bytes {
          Divider()
          ShadowListRow(title: Text("On this device", tableName: "Library"), value: Text(verbatim: StorageText.bytes(bytes)))
        }
      } header: {
        ShadowSectionHeader(Text("About this novel", tableName: "Library"))
      }
    }
  }

  private var followCaption: Text {
    item.work.source == nil
      ? Text("It came from a file, so there is no catalog to check for new chapters.", tableName: "Library")
      : Text("Check its catalog for new chapters.", tableName: "Library")
  }

  private var rowLayout: AnyLayout {
    dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.space1)) : AnyLayout(HStackLayout(spacing: Spacing.space2))
  }

  @ViewBuilder
  private var rowSpacer: some View {
    if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
  }

  private var statusRow: some View {
    rowLayout {
      Text("Status", tableName: "Library").shadowFont(.body)
      rowSpacer
      Picker(
        selection: Binding(get: { item.status?.known }, set: { status in if let status { Task { await model.setStatus(status) } } })
      ) {
        if item.status?.known == nil { Text("No status", tableName: "Library").tag(LibraryStatus?.none) }
        ForEach(LibraryStatus.allCases, id: \.self) { status in LibraryText.status(status).tag(LibraryStatus?.some(status)) }
      } label: {
        Text("Status", tableName: "Library")
      }
      .pickerStyle(.menu)
      .labelsHidden()
      .accessibilityIdentifier(LibraryAccessibilityID.novelStatus)
    }
    .padding(.horizontal, Spacing.space4)
    .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? Spacing.space3 : 0)
    .frame(maxWidth: .infinity, minHeight: ShadowMetrics.tapTarget, alignment: .leading)
  }

  private var ratingRow: some View {
    rowLayout {
      Text("Rating", tableName: "Library").shadowFont(.body)
      rowSpacer
      stars
    }
    .padding(.leading, Spacing.space4)
    .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? Spacing.space3 : 0)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// Clear keeps its place while there is nothing to clear, so rating never moves the stars.
  private var stars: some View {
    HStack(spacing: 0) {
      ForEach(1...5, id: \.self) { stars in
        Button {
          Task { await model.setRating(stars) }
        } label: {
          Label {
            Text("\(stars) stars", tableName: "Library")
          } icon: {
            Image(systemName: stars <= (item.rating ?? 0) ? "star.fill" : "star")
          }
          .labelStyle(.iconOnly)
          .foregroundStyle(ShadowColor.accentText)
          .frame(minWidth: ShadowMetrics.tapTarget, minHeight: ShadowMetrics.tapTarget)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(stars == item.rating ? .isSelected : [])
        .accessibilityIdentifier(LibraryAccessibilityID.rating(stars))
      }
      Button {
        Task { await model.setRating(nil) }
      } label: {
        Label {
          Text("Clear Rating", tableName: "Library")
        } icon: {
          Image(systemName: "xmark.circle")
        }
        .labelStyle(.iconOnly)
        .foregroundStyle(ShadowColor.textTertiary)
        .frame(minWidth: ShadowMetrics.tapTarget, minHeight: ShadowMetrics.tapTarget)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .opacity(item.rating == nil ? 0 : 1)
      .disabled(item.rating == nil)
      .accessibilityHidden(item.rating == nil)
      .accessibilityIdentifier(LibraryAccessibilityID.novelClearRating)
    }
    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
  }
}

private struct FlowingTags: View {
  let shelves: [ShelfSummary]
  let item: LibraryEntry
  let model: NovelPageModel

  var body: some View {
    ScrollView(.horizontal) {
      HStack(spacing: Spacing.space2) {
        ForEach(shelves, id: \.shelf.id) { summary in
          ShadowTag(
            Text(verbatim: summary.shelf.name), identifier: LibraryAccessibilityID.novelShelf(summary.shelf.id),
            isSelected: Binding(get: { item.shelves.contains(summary.shelf.id) }, set: { _ in Task { await model.toggle(summary.shelf.id) } }))
        }
      }
    }
    .scrollIndicators(.hidden)
  }
}

private struct NovelNotes: View {
  let model: NovelPageModel
  let open: (NovelID, ReadingAnchor?) -> Void
  @State private var removing: BookmarkRecord?

  var body: some View {
    let bookmarks = model.detail.state.value??.bookmarks ?? []
    if bookmarks.isEmpty {
      ShadowContentUnavailable(
        Text("No bookmarks", tableName: "Library"), systemImage: "bookmark",
        message: Text("Bookmarks and notes you add while reading show up here.", tableName: "Library"), identifier: LibraryAccessibilityID.novelNoBookmarks)
    } else {
      ShadowGroupedSection {
        ForEach(bookmarks, id: \.id) { bookmark in
          row(bookmark)
          if bookmark.id != bookmarks.last?.id { Divider() }
        }
      }
      .shadowAlert(
        Text("Remove this bookmark?", tableName: "Library"), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
        presenting: removing
      ) { bookmark in
        Button(role: .destructive) {
          Task { await model.removeBookmark(bookmark) }
        } label: {
          Text("Remove Bookmark", tableName: "Library")
        }
        .accessibilityIdentifier(LibraryAccessibilityID.removeBookmarkConfirm)
        Button(role: .cancel) {
        } label: {
          Text("Cancel", tableName: "Library")
        }
        .accessibilityIdentifier(LibraryAccessibilityID.removeBookmarkCancel)
      } message: { bookmark in
        if let note = bookmark.note, !note.isEmpty { Text("Its note is removed with it.", tableName: "Library") }
      }
    }
  }

  private func row(_ bookmark: BookmarkRecord) -> some View {
    HStack(spacing: Spacing.space2) {
      Button {
        open(model.novel, ReadingAnchor(chapter: bookmark.chapter, fraction: .start, paragraphIndex: bookmark.paragraphIndex, paragraphHash: bookmark.paragraphHash))
      } label: {
        VStack(alignment: .leading, spacing: Spacing.space05) {
          Text(verbatim: chapterTitle(bookmark)).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary)
          if let note = bookmark.note, !note.isEmpty {
            Text(verbatim: note).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).lineLimit(3)
          }
          Text(Date(timeIntervalSince1970: TimeInterval(bookmark.createdAtMillis) / 1000), format: .dateTime.day().month().year())
            .shadowFont(.caption)
            .foregroundStyle(ShadowColor.textTertiary)
        }
        .frame(maxWidth: .infinity, minHeight: ShadowMetrics.tapTarget, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier(LibraryAccessibilityID.bookmarkRow(bookmark.id))
      Button(role: .destructive) {
        removing = bookmark
      } label: {
        Label {
          Text("Remove Bookmark", tableName: "Library")
        } icon: {
          Image(systemName: "trash")
        }
        .labelStyle(.iconOnly)
        .frame(minWidth: ShadowMetrics.tapTarget, minHeight: ShadowMetrics.tapTarget)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .foregroundStyle(ShadowColor.textTertiary)
      .accessibilityIdentifier(LibraryAccessibilityID.removeBookmarkRow(bookmark.id))
    }
    .padding(.horizontal, Spacing.space4)
    .padding(.vertical, Spacing.space2)
  }

  private func chapterTitle(_ bookmark: BookmarkRecord) -> String {
    let record = model.content.value??.listing.chapters.first { $0.record.chapter == bookmark.chapter }?.record
    guard let record else { return String(localized: "A chapter not on this device", table: "Library") }
    return String(localized: "\(record.number). \(record.title)", table: "Library")
  }
}
