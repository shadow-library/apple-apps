import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct SearchView: View {
  let hooks: SearchHooks
  @State private var model: SearchModel

  init(context: SearchContext, hooks: SearchHooks) {
    self.hooks = hooks
    _model = State(initialValue: SearchModel(context: context))
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        if model.offersCatalogs {
          Picker(selection: $model.area) {
            Text("Library", tableName: "Search").tag(SearchArea.library).accessibilityIdentifier(SearchAccessibilityID.scopeLibrary)
            Text("Catalogs", tableName: "Search").tag(SearchArea.catalogs).accessibilityIdentifier(SearchAccessibilityID.scopeCatalogs)
          } label: {
            Text("Search in", tableName: "Search")
          }
          .pickerStyle(.segmented)
          .labelsHidden()
          .accessibilityIdentifier(SearchAccessibilityID.scope)
        }
        if model.area == .catalogs { CatalogFilterBar(filters: $model.filters, facets: model.facets, hasText: !model.trimmed.isEmpty) }
        if model.isIdle {
          idle
        } else {
          switch model.area {
          case .library: libraryResults
          case .catalogs: catalogResults
          }
        }
      }
      .padding(.horizontal, Spacing.space4)
      .padding(.bottom, Spacing.space6)
      .frame(maxWidth: ShadowMetrics.readableWidth, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .navigationTitle(Text("Search", tableName: "Search"))
    .searchRootScreen()
    .searchablePinned(text: $model.text, prompt: fieldPrompt)
    .onSubmit(of: .search) { model.remember() }
    .task(id: model.key) { await model.run() }
    .task { await model.loadStatus() }
    .task(id: model.area) { if model.area == .catalogs { await model.loadFacets() } }
  }

  private var fieldPrompt: Text {
    switch model.area {
    case .library: Text("Titles, authors and chapter text", tableName: "Search")
    case .catalogs: Text("Titles, authors, genres and tags", tableName: "Search")
    }
  }

  private var explanation: Text {
    switch model.area {
    case .library: Text("Search finds words in your novels’ titles, authors and downloaded chapters, on this device.", tableName: "Search")
    case .catalogs: Text("Search finds novels in the lists of the catalogs you added, whether or not you downloaded them.", tableName: "Search")
    }
  }

  @ViewBuilder
  private var idle: some View {
    if !model.recent.isEmpty {
      VStack(alignment: .leading, spacing: Spacing.space2) {
        HStack {
          ShadowSectionHeader(Text("Recent searches", tableName: "Search"))
          Spacer(minLength: 0)
          Button {
            model.clearRecent()
          } label: {
            Text("Clear", tableName: "Search")
          }
          .buttonStyle(.shadowPlain)
          .accessibilityIdentifier(SearchAccessibilityID.clearRecent)
          .plainButtonAligned(to: .trailing)
        }
        ShadowGroupedSection {
          ForEach(model.recent, id: \.self) { search in
            Button {
              model.reuse(search)
            } label: {
              ShadowListRow(title: Text(verbatim: search)) {
                Image(systemName: "clock.arrow.circlepath").foregroundStyle(ShadowColor.textSecondary)
              }
            }
            .buttonStyle(.shadowRow)
            .accessibilityIdentifier(SearchAccessibilityID.recentRow(search))
            if search != model.recent.last { Divider() }
          }
        } footer: {
          Text("Kept on this device only.", tableName: "Search")
        }
      }
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier(SearchAccessibilityID.recentSection)
    } else {
      explanation
        .shadowFont(.subheadline)
        .foregroundStyle(ShadowColor.textSecondary)
        .accessibilityIdentifier(SearchAccessibilityID.prompt)
    }
    if model.area == .library { indexSection }
  }

  @ViewBuilder
  private var indexSection: some View {
    ShadowGroupedSection {
      VStack(alignment: .leading, spacing: Spacing.space3) {
        if model.isRebuilding {
          CancelableProgress(
            cancelTitle: Text("Stop Rebuilding", tableName: "Search"), cancelIdentifier: SearchAccessibilityID.rebuildStop, cancel: model.cancelRebuild
          ) {
            rebuildProgress
          }
        } else if let status = model.indexStatus {
          SearchText.status(status)
            .shadowFont(.subheadline)
            .foregroundStyle(ShadowColor.textSecondary)
            .accessibilityIdentifier(status.isComplete ? SearchAccessibilityID.indexComplete : SearchAccessibilityID.indexStatus)
        }
        if let failure = model.rebuildFailure {
          failure.text.shadowFont(.footnote).foregroundStyle(ShadowColor.dangerText).accessibilityIdentifier(SearchAccessibilityID.rebuildFailure)
        }
        if !model.isRebuilding {
          Button {
            model.startRebuild()
          } label: {
            Text("Rebuild Index", tableName: "Search")
          }
          .buttonStyle(.shadowBordered)
          .accessibilityIdentifier(SearchAccessibilityID.rebuild)
        }
      }
      .padding(Spacing.space4)
    } header: {
      ShadowSectionHeader(Text("Search index", tableName: "Search"))
    } footer: {
      Text("Rebuilding reads every downloaded chapter again. Use it if search misses text you know is there.", tableName: "Search")
    }
  }

  private var rebuildProgress: some View {
    Group {
      if let progress = model.rebuilding {
        ProgressView(value: Double(progress.indexedChapters), total: Double(max(progress.storedChapters, 1))) {
          Text("Indexing \(progress.indexedChapters) of \(progress.storedChapters) chapters…", tableName: "Search")
            .shadowFont(.caption)
            .foregroundStyle(ShadowColor.textSecondary)
        }
      } else {
        ProgressView().accessibilityLabel(Text("Search index", tableName: "Search"))
      }
    }
    .progressViewStyle(.shadowLinear)
    .accessibilityIdentifier(SearchAccessibilityID.rebuildProgress)
  }

  @ViewBuilder
  private var libraryResults: some View {
    switch model.results {
    case .none, .loading?:
      ProgressView().frame(maxWidth: .infinity, minHeight: 120).accessibilityIdentifier(SearchAccessibilityID.loading)
    case .failed(let error)?:
      ShadowContentUnavailable(Text("The search didn’t finish", tableName: "Search"), kind: .error, message: error.text, identifier: SearchAccessibilityID.failed)
    case .loaded(nil)?:
      noResults(Text("Type a word or a name to search for.", tableName: "Search"))
    case .loaded(let results?)?:
      if results.groups.isEmpty {
        noResults(Text("Nothing in your library matches. Only downloaded chapters are searched.", tableName: "Search"))
      } else {
        SearchText.count(results)
          .shadowFont(.footnote)
          .foregroundStyle(ShadowColor.textSecondary)
          .accessibilityIdentifier(SearchAccessibilityID.resultCount)
        ForEach(results.groups, id: \.novel) { group in
          SearchGroupView(group: group) { anchor in
            model.remember()
            hooks.openReader(group.novel, anchor, anchor == nil ? nil : model.trimmed)
          }
        }
        if results.isTruncated {
          Text("Showing the best matches. Add a word to narrow the search.", tableName: "Search")
            .shadowFont(.footnote)
            .foregroundStyle(ShadowColor.textSecondary)
            .accessibilityIdentifier(SearchAccessibilityID.truncated)
        }
      }
    }
  }

  @ViewBuilder
  private var catalogResults: some View {
    switch model.catalogResults?.listing {
    case .none, .loading?:
      ProgressView().frame(maxWidth: .infinity, minHeight: 120).accessibilityIdentifier(SearchAccessibilityID.loading)
    case .failed(let error)?:
      ShadowContentUnavailable(Text("The search didn’t finish", tableName: "Search"), kind: .error, message: error.text, identifier: SearchAccessibilityID.failed)
    case .loaded(let listing)?:
      if listing.hits.isEmpty {
        noResults(Text("No novel in your catalogs matches. Catalogs are searched as they were last refreshed.", tableName: "Search"))
      } else {
        ShadowGroupedSection {
          ForEach(listing.hits, id: \.rowKey) { hit in
            Button {
              model.remember()
              hooks.openCatalogNovel?(hit.source, hit.entry.id)
            } label: {
              ShadowListRow(
                title: Text(verbatim: hit.entry.title), subtitle: hit.entry.author.map { Text(verbatim: $0) },
                accessory: hooks.openCatalogNovel == nil ? .none : .chevron)
            }
            .buttonStyle(.shadowRow)
            .disabled(hooks.openCatalogNovel == nil)
            .accessibilityIdentifier(SearchAccessibilityID.catalogRow(source: hit.source, novel: hit.entry.id.text))
            if hit.rowKey != listing.hits.last?.rowKey { Divider() }
          }
        }
        if let pager = model.catalogResults { CatalogMoreFooter(pager: pager) }
      }
    }
  }

  private func noResults(_ message: Text) -> some View {
    ShadowContentUnavailable(Text("No matches", tableName: "Search"), kind: .noResults, message: message, identifier: SearchAccessibilityID.noResults)
  }
}

private struct SearchGroupView: View {
  let group: SearchGroup
  let open: (ReadingAnchor?) -> Void

  var body: some View {
    ShadowGroupedSection {
      Button {
        open(nil)
      } label: {
        VStack(alignment: .leading, spacing: Spacing.space05) {
          Text(titleText).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
          if let author = authorText { Text(author).shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary) }
        }
        .padding(.horizontal, Spacing.space4)
        .padding(.vertical, Spacing.space3)
        .frame(maxWidth: .infinity, minHeight: ShadowMetrics.tapTarget, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.shadowRow)
      .accessibilityIdentifier(SearchAccessibilityID.groupRow(novel: group.novel.text))
      ForEach(group.passages, id: \.place) { passage in
        Divider()
        Button {
          open(passage.target)
        } label: {
          VStack(alignment: .leading, spacing: Spacing.space1) {
            Text("Chapter \(passage.chapterNumber): \(passage.chapterTitle)", tableName: "Search")
              .shadowFont(.caption)
              .foregroundStyle(ShadowColor.textSecondary)
              .lineLimit(1)
            Text(SnippetText.highlighted(passage.snippet)).shadowFont(.subheadline).foregroundStyle(ShadowColor.textPrimary).multilineTextAlignment(.leading)
          }
          .padding(.horizontal, Spacing.space4)
          .padding(.vertical, Spacing.space2)
          .frame(maxWidth: .infinity, minHeight: ShadowMetrics.tapTarget, alignment: .leading)
          .contentShape(Rectangle())
        }
        .buttonStyle(.shadowRow)
        .accessibilityIdentifier(SearchAccessibilityID.passageRow(novel: group.novel.text, chapter: passage.chapter.text, paragraph: passage.paragraphIndex))
      }
    }
  }

  private var titleText: AttributedString {
    if let match = group.workMatch, match.kind == .title { return SnippetText.highlighted(match.snippet) }
    return AttributedString(group.title)
  }

  private var authorText: AttributedString? {
    if let match = group.workMatch, match.kind == .author { return SnippetText.highlighted(match.snippet) }
    return group.author.map { AttributedString($0) }
  }
}

/// Two passages may share a paragraph's text, so a row is keyed by where it is.
nonisolated struct PassagePlace: Hashable {
  let chapter: ChapterID
  let paragraph: Int
}

extension PassageHit {
  nonisolated var place: PassagePlace { PassagePlace(chapter: chapter, paragraph: paragraphIndex) }
}

enum SearchText {
  static func status(_ status: IndexStatus) -> Text {
    if status.storedChapters == 0 { return Text("No chapters are downloaded yet.", tableName: "Search") }
    if status.isComplete { return Text("All \(status.storedChapters) downloaded chapters are searchable.", tableName: "Search") }
    return Text("Searchable: \(status.indexedChapters) of \(status.storedChapters) downloaded chapters.", tableName: "Search")
  }

  static func count(_ results: SearchResults) -> Text {
    Text(
      verbatim: [String(localized: "\(results.groups.count) novels", table: "Search"), String(localized: "\(results.passageCount) passages", table: "Search")].joined(
        separator: ", "))
  }
}

extension View {
  fileprivate func searchablePinned(text: Binding<String>, prompt: Text) -> some View {
    #if os(iOS)
      searchable(text: text, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
    #else
      searchable(text: text, prompt: prompt)
    #endif
  }
}
