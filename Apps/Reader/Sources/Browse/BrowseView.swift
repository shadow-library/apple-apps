import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import ShadowReading
import SwiftUI

enum BrowseRoute: Hashable {
  case novel(source: UUID, novel: NovelID)
}

extension View {
  func browseDestinations(context: BrowseContext, hooks: BrowseHooks) -> some View {
    navigationDestination(for: BrowseRoute.self) { route in
      switch route {
      case .novel(let source, let novel): CatalogNovelView(source: source, novel: novel, context: context, hooks: hooks).id(route)
      }
    }
  }
}

struct BrowseView: View {
  let hooks: BrowseHooks
  let navigate: (BrowseRoute) -> Void
  @State private var model: BrowseModel
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  init(context: BrowseContext, hooks: BrowseHooks, source: UUID? = nil, navigate: @escaping (BrowseRoute) -> Void) {
    self.hooks = hooks
    self.navigate = navigate
    let model = BrowseModel(context: context)
    model.selectedSource = source
    _model = State(initialValue: model)
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        if !model.allSources.isEmpty {
          sourceChips
          banners
        }
        content
      }
      .padding(.horizontal, Spacing.space4)
      .padding(.bottom, Spacing.space6)
      .frame(maxWidth: ShadowMetrics.readableWidth * 1.5, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .navigationTitle(Text("Browse", tableName: "Browse"))
    .searchRootScreen()
    .browseSearchable(text: $model.search, count: model.novelCount)
    .refreshable { await model.refreshShown() }
    .toolbar { toolbar }
    .task { await model.observe() }
    .task(id: model.allSources.map(\.id)) { await model.refreshIfNeeded() }
    .task(id: model.homeKey) { await model.loadHome() }
    .task(id: model.queryKey) { await model.runQuery() }
    .sheet(isPresented: $model.addingCatalog) {
      NavigationStack {
        AddCatalogSheet(service: model.context.catalog) { added in model.selectedSource = added }
      }
    }
  }

  private var sourceChips: some View {
    ScrollView(.horizontal) {
      HStack(spacing: Spacing.space2) {
        ShadowTag(
          Text("All Catalogs", tableName: "Browse"), identifier: BrowseAccessibilityID.allSources,
          isSelected: Binding(get: { model.activeSource == nil }, set: { if $0 { model.selectedSource = nil } }))
        ForEach(model.allSources) { source in
          ShadowTag(
            Text(verbatim: source.name), identifier: BrowseAccessibilityID.sourceChip(source.id),
            isSelected: Binding(get: { model.activeSource == source.id }, set: { model.selectedSource = $0 ? source.id : nil }))
        }
      }
    }
    .scrollIndicators(.hidden)
  }

  @ViewBuilder
  private var banners: some View {
    if !model.isOnline {
      ShadowCallout(
        Text("You’re offline", tableName: "Browse"), message: lastRefreshedText ?? Text("Browsing shows what was downloaded before.", tableName: "Browse"),
        intent: .info, systemImage: "wifi.slash", identifier: BrowseAccessibilityID.offline)
    } else if model.isStale, let text = lastRefreshedText {
      ShadowCallout(
        Text("This list may be out of date", tableName: "Browse"), message: text, intent: .info, systemImage: "clock.arrow.circlepath",
        identifier: BrowseAccessibilityID.stale)
    }
    ForEach(model.shownSources.filter { model.refreshFailures[$0.id] != nil }) { source in
      if let failure = model.refreshFailures[source.id] {
        ShadowCallout(
          Text("\(source.name) couldn’t be refreshed", tableName: "Browse"), message: failure.text, intent: .warning,
          identifier: BrowseAccessibilityID.refreshFailure(source.id)
        ) {
          if model.refusedAccess.contains(source.id), let openSource = hooks.openSource {
            Button {
              openSource(source.id)
            } label: {
              Text("Open Catalog", tableName: "Browse")
            }
            .accessibilityIdentifier(BrowseAccessibilityID.openSource(source.id))
          }
        }
      }
    }
    if model.isRefreshing {
      HStack(spacing: Spacing.space2) {
        ProgressView().controlSize(.small)
        Text("Refreshing…", tableName: "Browse").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      }
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier(BrowseAccessibilityID.refreshing)
    } else if model.isOnline, !model.isStale, let text = lastRefreshedText {
      text.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).accessibilityIdentifier(BrowseAccessibilityID.lastRefreshed)
    }
  }

  private var lastRefreshedText: Text? {
    model.lastRefreshed.map { Text("Updated \(Text($0, format: .relative(presentation: .named)))", tableName: "Browse") }
  }

  @ViewBuilder
  private var content: some View {
    if case .loaded(let sources) = model.sources.state, sources.isEmpty {
      ShadowContentUnavailable(
        Text("No catalogs yet", tableName: "Browse"), systemImage: "square.grid.2x2",
        message: Text("A catalog is a set of novels someone publishes. Add one with its address to browse and download from it.", tableName: "Browse"),
        identifier: BrowseAccessibilityID.noSources
      ) {
        Button {
          model.addingCatalog = true
        } label: {
          Text("Add Catalog", tableName: "Browse")
        }
        .accessibilityIdentifier(BrowseAccessibilityID.noSourcesAdd)
      }
    } else if case .failed(let error) = model.sources.state {
      ShadowContentUnavailable(Text("Your catalogs couldn’t be read", tableName: "Browse"), kind: .error, message: error.text, identifier: BrowseAccessibilityID.failed)
    } else if model.isQuerying {
      filterBar
      results
    } else {
      filterBar
      homeContent
    }
  }

  @ViewBuilder
  private var results: some View {
    switch model.results {
    case .none, .loading?:
      ProgressView().frame(maxWidth: .infinity, minHeight: 120).accessibilityIdentifier(BrowseAccessibilityID.loading)
    case .failed(let error)?:
      ShadowContentUnavailable(Text("The search didn’t finish", tableName: "Browse"), kind: .error, message: error.text, identifier: BrowseAccessibilityID.failed)
    case .loaded(let hits)?:
      if hits.isEmpty {
        ShadowContentUnavailable(
          Text("No matches", tableName: "Browse"), kind: .noResults,
          message: Text("No novel in these catalogs matches. Try fewer words or clear the filters.", tableName: "Browse"), identifier: BrowseAccessibilityID.noResults)
      } else {
        BrowseList(hits: hits, model: model, navigate: navigate, row: BrowseAccessibilityID.resultRow)
          .accessibilityIdentifier(BrowseAccessibilityID.resultsSection)
      }
    }
  }

  @ViewBuilder
  private var homeContent: some View {
    switch model.home {
    case .loading:
      ProgressView().frame(maxWidth: .infinity, minHeight: 160).accessibilityIdentifier(BrowseAccessibilityID.loading)
    case .failed(let error):
      ShadowContentUnavailable(Text("The catalogs couldn’t be read", tableName: "Browse"), kind: .error, message: error.text, identifier: BrowseAccessibilityID.failed) {
        Button {
          Task { await model.loadHome() }
        } label: {
          Text("Try Again", tableName: "Browse")
        }
        .accessibilityIdentifier(BrowseAccessibilityID.retry)
      }
    case .loaded(let home):
      if home.isEmpty {
        ShadowContentUnavailable(
          Text("Nothing downloaded yet", tableName: "Browse"), systemImage: "arrow.down.circle",
          message: Text("Refresh to download this catalog’s list of novels. Browsing then works offline.", tableName: "Browse"),
          identifier: BrowseAccessibilityID.emptyMirror
        ) {
          Button {
            Task { await model.refreshShown() }
          } label: {
            Text("Refresh", tableName: "Browse")
          }
          .disabled(model.isRefreshing)
          .accessibilityIdentifier(BrowseAccessibilityID.emptyMirrorRefresh)
        }
      } else {
        if !home.recent.isEmpty { recent(home.recent) }
        if !home.tags.isEmpty { tags(home.tags) }
        VStack(alignment: .leading, spacing: Spacing.space2) {
          ShadowSectionHeader(Text("All novels", tableName: "Browse"))
          BrowseList(hits: home.all, model: model, navigate: navigate, row: BrowseAccessibilityID.novelRow)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(BrowseAccessibilityID.allSection)
      }
    }
  }

  private var recentWidth: CGFloat { dynamicTypeSize.isAccessibilitySize ? 208 : 104 }

  private func recent(_ hits: [CatalogSearchHit]) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      ShadowSectionHeader(Text("Recently updated", tableName: "Browse"))
      ScrollView(.horizontal) {
        LazyHStack(alignment: .top, spacing: Spacing.space3) {
          ForEach(hits, id: \.rowKey) { hit in
            Button {
              navigate(.novel(source: hit.source, novel: hit.entry.id))
            } label: {
              VStack(alignment: .leading, spacing: Spacing.space1) {
                CoverView(request: hit.coverRequest, badges: CoverBadges(newChapters: nil, isOnDevice: true))
                  .frame(width: recentWidth)
                  .overlay(alignment: .topLeading) {
                    Text("Ch. \(hit.entry.chapters)", tableName: "Browse")
                      .shadowFont(.caption2)
                      .fontWeight(.semibold)
                      .foregroundStyle(ShadowColor.onAccent)
                      .padding(.horizontal, Spacing.space2)
                      .padding(.vertical, Spacing.space05)
                      .background(ShadowColor.accent, in: Capsule())
                      .padding(Spacing.space1)
                      .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                  }
                Text(verbatim: hit.entry.title).shadowFont(.footnote).foregroundStyle(ShadowColor.textPrimary).lineLimit(2)
                if let updated = hit.updatedAt {
                  Text(updated, format: .relative(presentation: .named)).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
                }
              }
              .frame(width: recentWidth, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(BrowseAccessibilityID.recentRow(source: hit.source, novel: hit.entry.id.text))
          }
        }
      }
      .scrollIndicators(.hidden)
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(BrowseAccessibilityID.recentSection)
  }

  private func tags(_ tags: [CatalogTagCount]) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      ShadowSectionHeader(Text("Tags", tableName: "Browse"))
      ShadowFlowLayout {
        ForEach(tags, id: \.tag) { tag in
          ShadowTag(
            Text("\(Text(verbatim: tag.tag)) \(Text(tag.count, format: .number).foregroundStyle(ShadowColor.textTertiary))", tableName: "Browse"),
            identifier: BrowseAccessibilityID.tag(tag.tag)
          ) { model.select(tag: tag.tag) }
        }
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(BrowseAccessibilityID.tagsSection)
  }

  @ViewBuilder
  private var filterBar: some View {
    let languages = model.home.value?.languages ?? []
    let tags = model.home.value?.tags ?? []
    HStack(spacing: Spacing.space2) {
      Menu {
        Group {
          ShadowMenuChoice(isSelected: model.filters.tag == nil, identifier: BrowseAccessibilityID.anyTag) {
            model.filters.tag = nil
          } title: {
            Text("Any Tag", tableName: "Browse")
          }
          ForEach(tags, id: \.tag) { tag in
            ShadowMenuChoice(isSelected: model.filters.tag == tag.tag, identifier: BrowseAccessibilityID.tagOption(tag.tag)) {
              model.filters.tag = tag.tag
            } title: {
              Text(verbatim: tag.tag)
            }
          }
          Divider()
          if !languages.isEmpty {
            ShadowMenuChoice(isSelected: model.filters.language == nil, identifier: BrowseAccessibilityID.anyLanguage) {
              model.filters.language = nil
            } title: {
              Text("Any Language", tableName: "Browse")
            }
            ForEach(languages, id: \.self) { language in
              ShadowMenuChoice(isSelected: model.filters.language == language, identifier: BrowseAccessibilityID.languageOption(language)) {
                model.filters.language = language
              } title: {
                Text(verbatim: BrowseText.language(language))
              }
            }
            Divider()
          }
          ShadowMenuChoice(isSelected: model.filters.recency == nil, identifier: BrowseAccessibilityID.anyTime) {
            model.filters.recency = nil
          } title: {
            Text("Any Time", tableName: "Browse")
          }
          ForEach(BrowseRecency.allCases) { recency in
            ShadowMenuChoice(isSelected: model.filters.recency == recency, identifier: BrowseAccessibilityID.recencyOption(recency.rawValue)) {
              model.filters.recency = recency
            } title: {
              BrowseText.recency(recency)
            }
          }
        }
        .shadowMenuContent()
      } label: {
        Label {
          Text("Filters", tableName: "Browse")
        } icon: {
          Image(systemName: model.filters.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }
      }
      .accessibilityIdentifier(BrowseAccessibilityID.filters)
      if let tag = model.filters.tag { ShadowBadge(Text(verbatim: tag), intent: .accent) }
      if let language = model.filters.language { ShadowBadge(Text(verbatim: BrowseText.language(language)), intent: .accent) }
      if let recency = model.filters.recency { ShadowBadge(BrowseText.recency(recency), intent: .accent) }
      Spacer(minLength: 0)
      if !model.filters.isEmpty {
        Button {
          model.clearFilters()
        } label: {
          Text("Clear Filters", tableName: "Browse")
        }
        .buttonStyle(.shadowPlain)
        .accessibilityIdentifier(BrowseAccessibilityID.clearFilters)
      }
    }
  }

  @ToolbarContentBuilder
  private var toolbar: some ToolbarContent {
    ToolbarItem(placement: .primaryAction) {
      Button {
        model.addingCatalog = true
      } label: {
        Label {
          Text("Add Catalog", tableName: "Browse")
        } icon: {
          Image(systemName: "plus")
        }
      }
      .shadowBarItem()
      .accessibilityIdentifier(BrowseAccessibilityID.addCatalog)
    }
    ToolbarItem(placement: .primaryAction) {
      Button {
        Task { await model.refreshShown() }
      } label: {
        Label {
          Text("Refresh", tableName: "Browse")
        } icon: {
          Image(systemName: "arrow.clockwise")
        }
      }
      .keyboardShortcut("r", modifiers: .command)
      .shadowBarItem()
      .disabled(model.isRefreshing || model.allSources.isEmpty)
      .accessibilityIdentifier(BrowseAccessibilityID.refresh)
    }
  }
}

private struct BrowseList: View {
  let hits: [CatalogSearchHit]
  let model: BrowseModel
  let navigate: (BrowseRoute) -> Void
  let row: (_ source: UUID, _ novel: String) -> String

  var body: some View {
    ShadowGroupedSection {
      LazyVStack(spacing: 0) {
        ForEach(hits, id: \.rowKey) { hit in
          Button {
            navigate(.novel(source: hit.source, novel: hit.entry.id))
          } label: {
            BrowseRow(hit: hit, sourceName: model.allSources.count > 1 ? model.source(hit.source)?.name : nil, isInLibrary: model.isInLibrary(hit.entry.id))
          }
          .buttonStyle(.shadowRow)
          .accessibilityIdentifier(row(hit.source, hit.entry.id.text))
          if hit.rowKey != hits.last?.rowKey { Divider() }
        }
      }
    }
  }
}

private struct BrowseRow: View {
  let hit: CatalogSearchHit
  let sourceName: String?
  let isInLibrary: Bool

  var body: some View {
    HStack(spacing: Spacing.space3) {
      CoverView(request: hit.coverRequest, cornerRadius: Radius.sm).frame(width: 48)
      VStack(alignment: .leading, spacing: Spacing.space05) {
        Text(verbatim: hit.entry.title).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary).lineLimit(2).multilineTextAlignment(.leading)
        BrowseText.byline(hit.entry, sourceName: sourceName).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).lineLimit(2)
      }
      Spacer(minLength: 0)
      if isInLibrary { ShadowBadge(Text("In Library", tableName: "Browse"), intent: .success) }
    }
    .padding(.horizontal, Spacing.space4)
    .padding(.vertical, Spacing.space2)
    .frame(maxWidth: .infinity, minHeight: ShadowMetrics.tapTarget, alignment: .leading)
    .contentShape(Rectangle())
  }
}

enum BrowseText {
  static func byline(_ entry: ShardEntry, sourceName: String?) -> Text {
    var parts = [String]()
    if let author = entry.author { parts.append(author) }
    parts.append(String(localized: "\(entry.chapters) chapters", table: "Browse"))
    if entry.status == .completed { parts.append(String(localized: "Completed", table: "Browse")) }
    if let sourceName { parts.append(sourceName) }
    return Text(verbatim: parts.joined(separator: " · "))
  }

  static func recency(_ recency: BrowseRecency) -> Text {
    switch recency {
    case .week: Text("In the Last Week", tableName: "Browse")
    case .month: Text("In the Last Month", tableName: "Browse")
    case .year: Text("In the Last Year", tableName: "Browse")
    }
  }

  static func language(_ code: String) -> String {
    Locale.current.localizedString(forIdentifier: code) ?? code
  }

  static func status(_ status: ReadingStatus?) -> Text? {
    switch status {
    case .ongoing: Text("Ongoing", tableName: "Browse")
    case .completed: Text("Completed", tableName: "Browse")
    case .hiatus: Text("Hiatus", tableName: "Browse")
    case .unknown, nil: nil
    }
  }
}

extension CatalogSearchHit {
  var rowKey: String { BrowseAccessibilityID.rowKey(source: source, novel: entry.id.text) }

  var updatedAt: Date? { entry.updatedAtMillis.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000) } }

  var coverRequest: CoverRequest {
    CoverRequest(novel: entry.id, title: entry.title, author: entry.author, firstTag: entry.tags.first, revision: entry.revision, isOnDevice: true)
  }
}

extension View {
  fileprivate func browseSearchable(text: Binding<String>, count: Int?) -> some View {
    let prompt = count.map { Text("Search \($0) novels", tableName: "Browse") } ?? Text("Search catalogs", tableName: "Browse")
    #if os(iOS)
      return searchable(text: text, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
    #else
      return searchable(text: text, prompt: prompt)
    #endif
  }
}
