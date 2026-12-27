import FolioCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// The start page of a wide window: the day, what was open last, and the pages the owner marked.
struct StartPage: View {
  let services: FolioServices
  let window: FolioWindowModel
  @State private var model: StartPageModel
  @Environment(\.dynamicTypeSize) private var typeSize

  init(services: FolioServices, window: FolioWindowModel) {
    self.services = services
    self.window = window
    _model = State(initialValue: StartPageModel(workspace: services.workspace))
  }

  private var navigator: FolioNavigator { window.navigator }
  private var actions: PageActions { PageActions(services: services, window: window) }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space8) {
        VStack(alignment: .leading, spacing: Spacing.space5) {
          StartPageGreeting(today: services.day.today, workspace: services.workspace)
          quickActions
        }
        madeToday
        if let failure = model.failure {
          LibraryFailure(failure: failure, identifier: LibraryAccessibilityID.homeRetry) { model.retry() }
        } else if let recent = model.recent {
          if recent.isEmpty { empty } else { cards(recent) }
          lists
        } else {
          ShadowLoading(Text("Loading", tableName: "Workspace"), extent: .section)
        }
      }
      .padding(Spacing.space6)
      .frame(maxWidth: LibraryMetrics.homeWidth, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .task(id: model.attempt) { await model.followOpened() }
    .task(id: model.attempt) { await model.followEdited() }
    .task(id: services.day.today) { await model.followRecurring(on: services.day.today) }
    .task(id: model.recent?.map(\.id)) { if let recent = model.recent { await model.followCovers(of: recent.map(\.id)) } }
  }

  private var quickActions: some View {
    ShadowFlowLayout(spacing: Spacing.space2) {
      quickAction(Text("New Page", tableName: "Workspace"), "square.and.pencil", LibraryAccessibilityID.homeNewPage) { navigator.sheet = .newPage(.workspace) }
      quickAction(Text("New from Template…", tableName: "Workspace"), "square.on.square.dashed", LibraryAccessibilityID.homeNewFromTemplate) {
        navigator.sheet = .templatePicker(.newPage(.workspace))
      }
      quickAction(Text("Import…", tableName: "Workspace"), "square.and.arrow.down", LibraryAccessibilityID.homeImport) { navigator.sheet = .importFiles([]) }
    }
  }

  private func quickAction(_ title: Text, _ systemImage: String, _ identifier: String, action: @escaping () -> Void) -> some View {
    Button(action: action) { Label(title: { title }, icon: { Image(systemName: systemImage) }) }.buttonStyle(.shadowBordered).accessibilityIdentifier(identifier)
  }

  @ViewBuilder
  private var madeToday: some View {
    let pages = model.madeToday(services.day.today)
    if !pages.isEmpty {
      VStack(alignment: .leading, spacing: Spacing.space2) {
        ShadowSectionHeader(Text("Made for today", tableName: "Workspace"))
        ForEach(pages) { page in row(page, LibraryAccessibilityID.homeToday(page.id)) }
      }
    }
  }

  private func cards(_ pages: [RecentPage]) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      ShadowSectionHeader(Text("Recent", tableName: "Workspace"))
      LazyVGrid(
        columns: [
          GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? RecentCard.width * RecentCard.largeTypeScale : RecentCard.width), spacing: Spacing.space4, alignment: .top)
        ], alignment: .leading, spacing: Spacing.space4
      ) {
        ForEach(pages) { page in
          RecentCard(page: page, cover: model.covers[page.id], width: nil, identifier: LibraryAccessibilityID.homeCard(page.id)) { navigator.open(.page(page.id)) }
        }
      }
    }
  }

  private var lists: some View {
    let favorites = services.library.tree?.favorites ?? []
    let edited = model.editedElsewhere
    return LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: Spacing.space8, alignment: .top)], alignment: .leading, spacing: Spacing.space8) {
      if !favorites.isEmpty {
        VStack(alignment: .leading, spacing: Spacing.space2) {
          ShadowSectionHeader(Text("Favorites", tableName: "Workspace"))
          ForEach(favorites) { page in row(page, LibraryAccessibilityID.homeFavorite(page.id)) }
        }
      }
      if !edited.isEmpty {
        VStack(alignment: .leading, spacing: Spacing.space2) {
          ShadowSectionHeader(Text("Recently edited", tableName: "Workspace"))
          ForEach(edited) { page in
            PageListRow(page: page, identifier: LibraryAccessibilityID.homeEdited(page.id)) { navigator.open(.page(page.id)) }
              .contextMenu { PageActionsMenu(page: page.id, known: page.page).shadowMenuContent() }
          }
        }
      }
    }
  }

  private func row(_ page: PageSummary, _ identifier: String) -> some View {
    Button {
      navigator.open(.page(page.id))
    } label: {
      OutlinePageLabel(page: page).frame(minHeight: ShadowDensity.current == .touch ? ShadowMetrics.rowTouch : ShadowMetrics.rowMac)
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(identifier)
    .contextMenu { PageActionsMenu(page: page.id, known: page).shadowMenuContent() }
  }

  private var empty: some View {
    ShadowContentUnavailable(
      Text("Your workspace is empty", tableName: "Workspace"), systemImage: "doc.text",
      message: Text("Make a first page, begin with a template, or bring in what you have.", tableName: "Workspace")
    )
    .frame(maxWidth: .infinity)
  }
}

private struct StartPageGreeting: View {
  let today: CivilDate
  let workspace: FolioWorkspace

  var body: some View {
    TimelineView(.everyMinute) { _ in
      VStack(alignment: .leading, spacing: Spacing.space1) {
        Text(verbatim: today.date(in: .gmt).formatted(Self.day)).shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
        Text(Greeting.text(hour: workspace.moment().minute / 60))
          .shadowFont(.largeTitle)
          .foregroundStyle(ShadowColor.textPrimary)
          .accessibilityAddTraits(.isHeader)
      }
    }
  }

  private static var day: Date.FormatStyle { Date.FormatStyle(timeZone: .gmt).weekday(.wide).day().month(.wide) }
}
