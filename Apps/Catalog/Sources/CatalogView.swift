import ShadowDesignSystem
import SwiftUI

struct CatalogView: View {
  @Bindable var model: CatalogModel

  var body: some View {
    #if os(macOS)
      if let demo = model.demo {
        CatalogDemoHost(component: demo, close: model.closeDemo)
      } else {
        catalog
      }
    #else
      catalog
        .fullScreenCover(item: $model.demo) { demo in
          CatalogDemoHost(component: demo, close: model.closeDemo)
        }
    #endif
  }

  private var catalog: some View {
    NavigationSplitView(columnVisibility: $model.columnVisibility) {
      CatalogSidebar(selection: $model.sidebarSelection)
        .toolbar {
          ToolbarItem { AppearanceMenu(appearance: $model.appearance) }
        }
    } detail: {
      NavigationStack {
        CatalogDetail(page: model.selection, appearance: $model.appearance)
      }
    }
    .task { model.openLaunchPage() }
  }
}

struct CatalogSidebar: View {
  @Binding var selection: CatalogPage?

  var body: some View {
    List(selection: $selection) {
      ForEach(CatalogGroup.allCases) { group in
        Section {
          ForEach(group.pages) { page in
            Label(page.title, systemImage: page.systemImage).tag(page)
          }
        } header: {
          Text(group.title).foregroundStyle(ShadowColor.textSecondary)
        }
      }
    }
    .tint(ShadowColor.accent)
    .navigationTitle("Catalog")
  }
}

struct CatalogDetail: View {
  let page: CatalogPage?
  @Binding var appearance: CatalogAppearance

  var body: some View {
    Group {
      switch page {
      case .tokens: TokensPage()
      case .component(let component): component.page
      case nil: ContentUnavailableView("Select a component", systemImage: "square.grid.2x2")
      }
    }
    .navigationTitle(page?.title ?? "Catalog")
    .toolbar {
      if page != nil {
        ToolbarItem { AppearanceMenu(appearance: $appearance) }
      }
    }
    .accessibilityIdentifier(page.map { "catalog-page-\($0.id)" } ?? "catalog-empty")
  }
}

struct AppearanceMenu: View {
  @Binding var appearance: CatalogAppearance

  var body: some View {
    Menu {
      Picker("Appearance", selection: $appearance) {
        ForEach(CatalogAppearance.allCases) { option in
          Label(option.title, systemImage: option.systemImage).tag(option)
        }
      }
      .shadowMenuContent()
    } label: {
      Label("Appearance", systemImage: appearance.systemImage)
    }
  }
}

#Preview {
  CatalogView(model: CatalogModel(launch: CatalogLaunchConfiguration()))
}
