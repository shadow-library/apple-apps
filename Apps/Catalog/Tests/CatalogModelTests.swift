import SwiftUI
import Testing

@testable import Catalog

@MainActor
@Suite("CatalogModel")
struct CatalogModelTests {
  @Test("should defer the launch page until the shell has appeared")
  func defersLaunchPage() {
    let model = CatalogModel(launch: CatalogLaunchConfiguration(page: .component(.list)))
    #expect(model.selection == nil)
    model.openLaunchPage()
    #expect(model.selection == .component(.list))
  }

  @Test("should open the launch page only once")
  func opensLaunchPageOnce() {
    let model = CatalogModel(launch: CatalogLaunchConfiguration(page: .component(.tabBar)))
    model.openLaunchPage()
    #expect(model.demo == .tabBar)
    model.closeDemo()
    model.openLaunchPage()
    #expect(model.demo == nil)
  }

  @Test("should present full-bleed components as a demo instead of selecting them")
  func presentsDemo() {
    let model = CatalogModel(launch: CatalogLaunchConfiguration())
    model.selection = .component(.button)
    model.sidebarSelection = .component(.navigationBar)
    #expect(model.demo == .navigationBar)
    #expect(model.selection == .component(.button))
  }

  @Test("should select scrolling and list pages in the detail column")
  func selectsPages() {
    let model = CatalogModel(launch: CatalogLaunchConfiguration())
    model.sidebarSelection = .component(.list)
    #expect(model.selection == .component(.list))
    #expect(model.demo == nil)
  }

  @Test("should keep the split view automatic when launched into a demo")
  func automaticColumnsForDemo() {
    #expect(CatalogModel(launch: CatalogLaunchConfiguration(page: .component(.sidebar))).columnVisibility == .automatic)
  }

  @Test("should show the list on launch when no page is open, also on an iPad held upright")
  func showsListWithoutPage() {
    #expect(CatalogModel(launch: CatalogLaunchConfiguration()).columnVisibility == .doubleColumn)
    #expect(CatalogModel(launch: CatalogLaunchConfiguration(page: .component(.list))).columnVisibility == .detailOnly)
  }

  @Test("should reopen with the chosen appearance, except in an automated launch")
  func remembersAppearance() throws {
    let suite = "catalog-model-tests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    CatalogModel(launch: CatalogLaunchConfiguration(), defaults: defaults).appearance = .dark
    #expect(CatalogModel(launch: CatalogLaunchConfiguration(), defaults: defaults).appearance == .dark)

    let automated = CatalogModel(launch: CatalogLaunchConfiguration(page: .component(.list)), defaults: defaults)
    #expect(automated.appearance == .system)
    automated.appearance = .light
    #expect(CatalogModel(launch: CatalogLaunchConfiguration(), defaults: defaults).appearance == .dark)
  }
}
