import FolioCore
import Foundation
import ShadowCore
import Testing

@testable import Folio

@Suite("FolioPlace", TestTimeLimit.quick)
struct FolioPlaceTests {
  nonisolated private static let places: [FolioPlace] =
    [
      .home, .page(PageID(UUID.v7())), .tag(TagID(UUID.v7())), .search, .templates, .template(TemplateID(UUID.v7())), .conflicts, .trash, .settings,
    ] + SettingsPage.allCases.map(FolioPlace.settingsPage)

  @Test("should read back every place it writes", arguments: places)
  func shouldReadBackEveryPlace(place: FolioPlace) throws {
    #expect(FolioPlace(text: place.text) == place)
    let data = try JSONEncoder().encode([place])
    #expect(try JSONDecoder().decode([FolioPlace].self, from: data) == [place])
  }

  @Test("should refuse text that names no place", arguments: ["", "page", "page/", "page/x", "home/", "home/1", "unknown", "tag/", "template", "settings/", "settings/x"])
  func shouldRefuseOtherText(text: String) {
    #expect(FolioPlace(text: text) == nil)
  }

  @Test("should find the tab of every place")
  func shouldFindTheTab() {
    for tab in FolioTab.allCases { #expect(FolioTab(of: tab.root) == tab) }
    #expect(FolioTab(of: .page(PageID(UUID.v7()))) == .workspace)
    #expect(FolioTab(of: .template(TemplateID(UUID.v7()))) == .templates)
    #expect(FolioTab(of: .settingsPage(.data)) == .settings)
  }
}
