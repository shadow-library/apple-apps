import ShadowCore
import ShadowUITesting
import XCTest

#if os(iOS)
  nonisolated final class ReaderPadFlows: XCTestCase {
    @MainActor
    func testShouldOpenANovelFromTheLibrary() throws {
      try Flow(
        id: "reader.pad.library", title: "A novel tapped in the Library column opens beside it", app: ReaderFlows.app, tags: ["pad", "library"],
        launch: ReaderFlows.library, devices: [.pad], orientation: .landscape,
        steps: [
          Step("Open the first novel", expected: "Its page fills the right column.") { context in
            try context.waitFor(AppAccessibilityID.detailPlaceholder)
            try context.tap(LibraryAccessibilityID.gridRow(novel: ReaderFlows.glassStair))
            try context.waitFor(LibraryAccessibilityID.novelSection)
          } assertions: { context in
            try context.requireAbsent(AppAccessibilityID.detailPlaceholder, because: "a novel is chosen")
            try context.requirePresent(LibraryAccessibilityID.gridRow(novel: ReaderFlows.harborLights), because: "the Library stays beside the novel")
          },
          Step("Open another novel", expected: "It takes the first one's place, so there is nothing to go back to.") { context in
            try context.tap(LibraryAccessibilityID.gridRow(novel: ReaderFlows.harborLights))
            try context.waitFor(LibraryAccessibilityID.novelMenu)
          } assertions: { context in
            try context.requirePresent(LibraryAccessibilityID.novelSection, because: "the other novel's page shows")
          },
          Step("Go to Browse", expected: "The right column asks for a novel from a catalog.") { context in
            try context.open("browse")
            try context.waitFor(AppAccessibilityID.detailPlaceholder)
          } assertions: { context in
            try context.requireAbsent(LibraryAccessibilityID.novelSection, because: "the Library's novel left with its section")
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldOpenACatalogNovelFromBrowse() throws {
      try Flow(
        id: "reader.pad.browse", title: "A novel tapped in Browse opens beside the list", app: ReaderFlows.app, tags: ["pad", "browse"], launch: ReaderFlows.catalog,
        devices: [.pad], orientation: .landscape,
        steps: [
          Step("Open a novel from the list", expected: "The catalog's page of the novel fills the right column.") { context in
            try context.open("browse")
            try context.waitFor(AppAccessibilityID.detailPlaceholder)
            try context.tapCatalogRow(BrowseAccessibilityID.novelRowBase, novel: ReaderFlows.harborLights, because: "the catalog lists it")
            try context.waitFor(BrowseAccessibilityID.novelDownload)
          } assertions: { context in
            try context.requireAbsent(AppAccessibilityID.detailPlaceholder, because: "a novel is chosen")
          }
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldOpenACatalogFromSettingsAndLeaveSettings() throws {
      try Flow(
        id: "reader.pad.settings", title: "Settings pages open beside Settings and leave with it", app: ReaderFlows.app, tags: ["pad", "settings"],
        launch: ReaderFlows.catalog, devices: [.pad], orientation: .landscape,
        steps: [
          Step("Open Sources", expected: "The catalogs fill the right column.") { context in
            try context.open("settings")
            try context.tap(SettingsAccessibilityID.sources)
            try context.waitFor(SettingsAccessibilityID.sourcesAdd)
          },
          Step("Open a catalog", expected: "Its page opens, with its name, access and Remove Catalog.") { context in
            try context.tapFirstRow(startingWith: "\(SettingsAccessibilityID.sourceRowBase).row.")
            try context.waitFor(SettingsAccessibilityID.sourceName)
          },
          Step("Open Storage", expected: "Storage takes the catalog's place.") { context in
            try context.tap(SettingsAccessibilityID.storage)
            try context.waitForAbsence(SettingsAccessibilityID.sourceName)
          },
          Step("Go through the other sections", expected: "Each shows its own empty page in the right column.") { context in
            for section in ["library", "browse", "updates", "search"] {
              try context.open(section)
              try context.waitFor(AppAccessibilityID.detailPlaceholder)
            }
          },
        ]
      ).run(in: self)
    }
  }
#endif
