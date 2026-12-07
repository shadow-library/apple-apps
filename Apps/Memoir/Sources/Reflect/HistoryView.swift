import MemoirCore
import ShadowAppShell
import ShadowDesignSystem
import ShadowStore
import SwiftUI

struct HistoryView: View {
  @State private var model: HistoryModel
  private let context: MemoirScreenContext

  init(context: MemoirScreenContext) {
    self.context = context
    _model = State(initialValue: HistoryModel(context: context))
  }

  var body: some View {
    HistoryScreen(model: model, context: context)
  }
}

private struct HistoryScreen: View {
  @Bindable var model: HistoryModel
  let context: MemoirScreenContext
  @State private var generation = 0
  @Environment(\.horizontalSizeClass) private var sizeClass
  @State private var screenWidth: CGFloat?
  @Environment(MemoirModules.self) private var modules: MemoirModules?

  private var isWide: Bool { sizeClass != .compact && MemoirColumns.fitsBeside(screenWidth: screenWidth) }
  private var moduleSelection: ModuleSelection { modules?.selection ?? .all }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space4) {
        Text("One stream of everything you have logged, newest first. Nothing here is deleted by a later correction — it is kept beside it.", tableName: "Reflect")
          .shadowFont(.subheadline)
          .foregroundStyle(ShadowColor.textSecondary)
        filters
        if isWide {
          HStack(alignment: .top, spacing: Spacing.space5) {
            stream.frame(maxWidth: ShadowMetrics.readableWidth)
            aside.frame(width: ShadowMetrics.inspector)
          }
        } else {
          stream
          totals
        }
      }
      .padding(Spacing.space4)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .onGeometryChange(for: CGFloat.self) {
      $0.size.width
    } action: {
      screenWidth = $0
    }
    .background(ShadowColor.surfaceApp)
    .searchable(text: $model.searchText, prompt: Text("Search everything you have logged", tableName: "Reflect"))
    .navigationTitle(Text(MemoirDestination.history.title))
    .shadowScreen(.root)
    .onChange(of: moduleSelection, initial: true) { model.apply(moduleSelection) }
    .task { await model.followToday() }
    .task { await model.observeLookups() }
    .task(id: model.searchText) { await model.applySearchAfterPause() }
    .task(id: ObservationKey(read: model.readKey, generation: generation)) { await model.observe() }
    .task(id: model.overallKey) { await model.observeOverall() }
  }

  private var filters: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      ShadowFlowLayout(spacing: Spacing.space2, lineSpacing: Spacing.space2) {
        ForEach(model.filters, id: \.self) { kind in
          ShadowTag(
            Text(verbatim: kind.map(ReflectCopy.kind) ?? ReflectCopy.everything),
            identifier: kind.map { ReflectAccessibilityID.historyFilter($0.rawValue) } ?? ReflectAccessibilityID.historyFilterAll,
            isSelected: Binding(get: { model.kind == kind }, set: { if $0 { model.filter(kind) } })
          )
        }
      }
      .accessibilityElement(children: .contain)
      .accessibilityLabel(Text("Record type", tableName: "Reflect"))
      .accessibilityIdentifier(ReflectAccessibilityID.historyFilters)
      if model.kindIsNotHeld {
        ShadowCallout(Text("Not kept on this device", tableName: "Reflect"), message: Text(verbatim: ReflectCopy.missingClasses(model.bodyClasses).joined(separator: " ")))
          .accessibilityElement(children: .contain).accessibilityIdentifier(ReflectAccessibilityID.historyNotHeld)
      }
    }
  }

  private var stream: some View {
    VStack(alignment: .leading, spacing: Spacing.space4) {
      streamContent
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder
  private var streamContent: some View {
    if let failure = model.day.failure {
      ShadowContentUnavailable(Text("History couldn’t be loaded", tableName: "Reflect"), kind: .error, message: failure.text, identifier: ReflectAccessibilityID.historyLoadFailure)
        .accessibilityElement(children: .contain)
    } else {
      switch model.history.state {
      case .loading:
        ProgressView().frame(maxWidth: .infinity)
      case .failed(let error):
        ShadowContentUnavailable(
          Text("Couldn’t load this right now", tableName: "Reflect"), kind: .error, message: error.text, identifier: ReflectAccessibilityID.historyLoadFailure
        ) {
          Button {
            generation += 1
          } label: {
            Text("Try Again", tableName: "Reflect")
          }
          .buttonStyle(.shadowBordered)
          .accessibilityIdentifier(ReflectAccessibilityID.historyRetry)
        }
        .accessibilityElement(children: .contain)
      case .loaded where model.recordCount == 0:
        ShadowContentUnavailable(
          Text("Nothing logged yet", tableName: "Reflect"), systemImage: MemoirDestination.history.systemImage,
          message: Text(verbatim: ReflectCopy.historyEmpty(model.modules)), identifier: ReflectAccessibilityID.historyEmpty
        )
        .accessibilityElement(children: .contain)
      case .loaded(let page):
        records(page)
      }
    }
  }

  @ViewBuilder
  private func records(_ page: HistoryPage) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      Text(verbatim: HistoryTotalsCopy.count(matched: page.records.total, isFiltered: model.isFiltered))
        .shadowFont(.headline)
        .foregroundStyle(ShadowColor.textPrimary)
      Text(verbatim: ReflectCopy.historySubtitle(model.modules))
        .shadowFont(.footnote)
        .foregroundStyle(ShadowColor.textSecondary)
    }
    if page.records.items.isEmpty {
      ShadowContentUnavailable(
        Text("Nothing matches that yet", tableName: "Reflect"), kind: .noResults,
        message: Text("Try a different record type, or clear the search. Everything you have logged is still here.", tableName: "Reflect"),
        identifier: ReflectAccessibilityID.historyNoMatches
      ) {
        Button {
          model.clearFilters()
        } label: {
          Text("Clear the Filters", tableName: "Reflect")
        }
        .buttonStyle(.shadowBordered)
        .accessibilityIdentifier(ReflectAccessibilityID.historyClearFilters)
      }
      .accessibilityElement(children: .contain)
    } else {
      ForEach(model.groups) { group in
        VStack(alignment: .leading, spacing: Spacing.space2) {
          Text(verbatim: group.label)
            .shadowFont(.subheadline)
            .fontWeight(.semibold)
            .foregroundStyle(ShadowColor.textSecondary)
            .accessibilityAddTraits(.isHeader)
          VStack(spacing: 0) {
            ForEach(group.rows, id: \.id) { row in
              rowLink(row)
              if row.id != group.rows.last?.id { Divider() }
            }
          }
          .shadowCard()
        }
      }
      pager
    }
  }

  @ViewBuilder
  private func rowLink(_ row: HistoryPresentation) -> some View {
    if isWide {
      Button {
        model.selection = row.id
      } label: {
        HistoryRow(row: row, isSelected: model.selection == row.id)
      }
      .buttonStyle(.shadowRow)
      .accessibilityAddTraits(model.selection == row.id ? .isSelected : [])
      .accessibilityIdentifier(ReflectAccessibilityID.historyRow(row.id))
    } else {
      NavigationLink(value: MemoirRoute.reflect(.record(row.id))) {
        HistoryRow(row: row, isSelected: false)
      }
      .buttonStyle(.shadowRow)
      .accessibilityIdentifier(ReflectAccessibilityID.historyRow(row.id))
    }
  }

  @ViewBuilder
  private var pager: some View {
    if model.pageCount > 1 {
      HStack(spacing: Spacing.space3) {
        Button {
          model.go(to: model.page - 1)
        } label: {
          Label {
            Text("Previous page", tableName: "Reflect")
          } icon: {
            Image(systemName: "chevron.backward")
          }
        }
        .disabled(model.page <= 1)
        .accessibilityIdentifier(ReflectAccessibilityID.historyPreviousPage)
        Spacer(minLength: Spacing.space2)
        Text("Page \(model.page) of \(model.pageCount)", tableName: "Reflect")
          .shadowFont(.footnote)
          .monospacedDigit()
          .foregroundStyle(ShadowColor.textSecondary)
          .accessibilityIdentifier(ReflectAccessibilityID.historyPage)
        Spacer(minLength: Spacing.space2)
        Button {
          model.go(to: model.page + 1)
        } label: {
          HStack(spacing: Spacing.space1) {
            Text("Next page", tableName: "Reflect")
            Image(systemName: "chevron.forward").accessibilityHidden(true)
          }
        }
        .disabled(model.page >= model.pageCount)
        .accessibilityIdentifier(ReflectAccessibilityID.historyNextPage)
      }
      .buttonStyle(.shadowBordered)
    }
  }

  @ViewBuilder
  private var aside: some View {
    VStack(alignment: .leading, spacing: Spacing.space4) {
      if let page = model.history.state.value, (model.recordCount ?? 0) > 0 {
        if let selection = model.selection {
          HistoryRecordPane(
            context: context, id: selection, kind: model.kind, search: model.search, listed: model.rows.first { $0.id == selection },
            bodyClasses: model.bodyClasses, modules: model.modules
          )
          .id(PaneKey(id: selection, kind: model.kind))
          .accessibilityElement(children: .contain)
          .accessibilityIdentifier(ReflectAccessibilityID.historyDetail)
        } else {
          Text("Select a record to see its details.", tableName: "Reflect")
            .shadowFont(.subheadline)
            .foregroundStyle(ShadowColor.textSecondary)
            .shadowCard()
            .accessibilityIdentifier(ReflectAccessibilityID.historyDetailEmpty)
        }
      }
      totals
    }
  }

  @ViewBuilder
  private var totals: some View {
    if let page = model.history.state.value, (model.recordCount ?? 0) > 0 {
      VStack(alignment: .leading, spacing: Spacing.space2) {
        Text("Totals for this view", tableName: "Reflect")
          .shadowFont(.headline)
          .foregroundStyle(ShadowColor.textPrimary)
          .accessibilityAddTraits(.isHeader)
        ForEach(HistoryTotalsCopy.lines(page.totals, modules: model.modules), id: \.self) { line in
          Text(verbatim: line).shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
        }
      }
      .shadowCard()
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier(ReflectAccessibilityID.historyTotals)
    }
  }

  private struct ObservationKey: Hashable {
    let read: HistoryReadKey?
    let generation: Int
  }

  private struct PaneKey: Hashable {
    let id: String
    let kind: HistoryKind?
  }
}

private struct HistoryRow: View {
  let row: HistoryPresentation
  let isSelected: Bool

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.space3) {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        HStack(spacing: Spacing.space2) {
          ShadowBadge(Text(verbatim: ReflectCopy.kind(row.kind)))
          if let time = row.time {
            Text(verbatim: time).shadowFont(.caption).monospacedDigit().foregroundStyle(ShadowColor.textSecondary)
          }
        }
        Text(verbatim: row.text)
          .shadowFont(.body)
          .foregroundStyle(ShadowColor.textPrimary)
          .lineLimit(2)
      }
      Spacer(minLength: Spacing.space2)
      Text(verbatim: row.value).shadowFont(.subheadline).monospacedDigit().foregroundStyle(ShadowColor.textSecondary)
    }
    .padding(.vertical, Spacing.space2)
    .padding(.horizontal, Spacing.space1)
    .background(isSelected ? ShadowColor.selectionRow : .clear, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }
}

/// The details of the record selected on a wide screen: the row on the page shown when it is there, otherwise the record among those the current
/// filter and search keep.
private struct HistoryRecordPane: View {
  @State private var model: HistoryRecordModel
  let search: String
  let modules: ModuleSelection
  let listed: HistoryPresentation?

  init(
    context: MemoirScreenContext, id: String, kind: HistoryKind?, search: String, listed: HistoryPresentation?, bodyClasses: Set<SyncClass>,
    modules: ModuleSelection
  ) {
    _model = State(initialValue: HistoryRecordModel(context: context, id: id, kind: kind, search: search, modules: modules, bodyClasses: bodyClasses))
    self.search = search
    self.modules = modules
    self.listed = listed
  }

  var body: some View {
    Group {
      if let failure = model.day.failure {
        ShadowContentUnavailable(
          Text("Couldn’t load this right now", tableName: "Reflect"), kind: .error, message: failure.text, identifier: ReflectAccessibilityID.historyDetailFailure
        )
        .accessibilityElement(children: .contain)
      } else if let listed {
        HistoryRecordDetail(presentation: listed, today: model.day.day?.today)
      } else {
        switch model.presentation {
        case .loading:
          ProgressView().frame(maxWidth: .infinity)
        case .failed(let error):
          ShadowContentUnavailable(
            Text("Couldn’t load this right now", tableName: "Reflect"), kind: .error, message: error.text, identifier: ReflectAccessibilityID.historyDetailFailure
          )
          .accessibilityElement(children: .contain)
        case .missing:
          Text("This record doesn’t match the current filter or search.", tableName: "Reflect")
            .shadowFont(.subheadline)
            .foregroundStyle(ShadowColor.textSecondary)
            .accessibilityIdentifier(ReflectAccessibilityID.historyDetailMissing)
        case .found(let presentation):
          HistoryRecordDetail(presentation: presentation, today: model.day.day?.today)
        }
      }
    }
    .shadowCard()
    .task { await model.followToday() }
    .task { await model.observeLookups() }
    .task(id: PaneRead(today: model.day.day?.today, search: search, modules: modules)) {
      model.search = search
      model.apply(modules)
      await model.observe()
    }
  }

  private struct PaneRead: Hashable {
    let today: LocalDate?
    let search: String
    let modules: ModuleSelection
  }
}

/// `features/history` detail card: the kind, the title, when, the fields and the way to the screen that owns the record.
struct HistoryRecordDetail: View {
  let presentation: HistoryPresentation
  let today: LocalDate?
  @Environment(MemoirModules.self) private var modules: MemoirModules?

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        Text(verbatim: ReflectCopy.kind(presentation.kind))
          .shadowFont(.caption)
          .foregroundStyle(ShadowColor.textSecondary)
        Text(verbatim: presentation.title)
          .shadowFont(.title3)
          .foregroundStyle(ShadowColor.textPrimary)
          .accessibilityAddTraits(.isHeader)
        Text(verbatim: presentation.when(today: today))
          .shadowFont(.subheadline)
          .foregroundStyle(ShadowColor.textSecondary)
      }
      VStack(alignment: .leading, spacing: Spacing.space2) {
        ForEach(presentation.fields, id: \.self) { field in
          LabeledContent {
            Text(verbatim: field.value).foregroundStyle(ShadowColor.textPrimary).multilineTextAlignment(.trailing)
          } label: {
            Text(verbatim: field.label).foregroundStyle(ShadowColor.textSecondary)
          }
          .shadowFont(.subheadline)
        }
      }
      if modules?.shows(presentation.link.route) ?? true {
        NavigationLink(value: presentation.link.route) {
          Text("Open in \(presentation.link.section)", tableName: "Reflect")
        }
        .buttonStyle(.shadowBordered)
        .accessibilityIdentifier(ReflectAccessibilityID.historyDetailOpen)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

#Preview {
  if let context = try? MemoirScreenContext.inMemory() {
    NavigationStack {
      HistoryView(context: context)
    }
  }
}
