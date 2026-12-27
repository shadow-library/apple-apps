import Foundation
import Testing

@testable import Reader

@Suite("Browse, Updates, Search and Settings accessibility ids", TestTimeLimit.quick)
struct BrowseUpdatesSearchSettingsAccessibilityIDTests {
  private static let source = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF") ?? UUID()

  private static let rows: [(area: String, ids: [String])] = [
    (
      "browse",
      [
        BrowseAccessibilityID.sourceChip(source), BrowseAccessibilityID.refreshFailure(source), BrowseAccessibilityID.tag("Slow Burn"),
        BrowseAccessibilityID.tagOption("Slow Burn"), BrowseAccessibilityID.languageOption("en"), BrowseAccessibilityID.recencyOption("week"),
        BrowseAccessibilityID.genre("Slow Burn"), BrowseAccessibilityID.genreOption("Slow Burn"), BrowseAccessibilityID.novelGenre("Slow Burn"),
        BrowseAccessibilityID.activeFilter("tag-Slow Burn"), BrowseAccessibilityID.sortOption("title"), BrowseAccessibilityID.statusOption("any"),
        BrowseAccessibilityID.kindOption("comic"), BrowseAccessibilityID.lengthOption("long"),
        BrowseAccessibilityID.recentRow(source: source, novel: "glass-stair"), BrowseAccessibilityID.novelRow(source: source, novel: "glass-stair"),
        BrowseAccessibilityID.resultRow(source: source, novel: "glass-stair"), BrowseAccessibilityID.novelTag("Slow Burn"),
      ]
    ),
    (
      "updates",
      [
        UpdatesAccessibilityID.novelRow(novel: "glass-stair"), UpdatesAccessibilityID.section("notDownloaded"), UpdatesAccessibilityID.state(novel: "glass-stair"),
        UpdatesAccessibilityID.update(novel: "glass-stair"), UpdatesAccessibilityID.download(novel: "glass-stair"),
        UpdatesAccessibilityID.replace(novel: "glass-stair"), UpdatesAccessibilityID.unfollow(novel: "glass-stair"),
        UpdatesAccessibilityID.retry(novel: "glass-stair"), UpdatesAccessibilityID.progress(novel: "glass-stair"),
        UpdatesAccessibilityID.failure(novel: "glass-stair"), UpdatesAccessibilityID.sourceFailure(source), UpdatesAccessibilityID.open(novel: "glass-stair"),
      ]
    ),
    (
      "search",
      [
        SearchAccessibilityID.recentRow("Rain at Dusk"), SearchAccessibilityID.groupRow(novel: "glass-stair"),
        SearchAccessibilityID.passageRow(novel: "glass-stair", chapter: "c1", paragraph: 3), SearchAccessibilityID.catalogRow(source: source, novel: "glass-stair"),
      ]
    ),
    (
      "settings",
      [
        SettingsAccessibilityID.sourceRow(source), SettingsAccessibilityID.followedRow(novel: "glass-stair"),
        SettingsAccessibilityID.downloadLimitOption(5_242_880), SettingsAccessibilityID.appearanceOption("dark"),
        SettingsAccessibilityID.sourceAccessOption("keys"), SettingsAccessibilityID.addAccessOption("s3"), SettingsAccessibilityID.addAccessOption("github"),
        SettingsAccessibilityID.addProviderOption("cloudflare"), SettingsAccessibilityID.sourceProvider("cloudflare"),
        SettingsAccessibilityID.addJurisdictionOption("eu"), SettingsAccessibilityID.addAddressingOption("path"),
      ]
    ),
  ]

  @Test("should name every fixed id with four segments under its area")
  func shouldShapeFixedIds() {
    let fixed = [
      ("browse", BrowseAccessibilityID.fixed), ("updates", UpdatesAccessibilityID.fixed), ("search", SearchAccessibilityID.fixed),
      ("settings", SettingsAccessibilityID.fixed),
    ]
    for (area, ids) in fixed {
      for id in ids {
        #expect(id.hasPrefix("reader.\(area)."), "\(id)")
        #expect(id.split(separator: ".").count == 4, "\(id)")
        #expect(!id.contains(" "), "\(id)")
      }
      #expect(Set(ids).count == ids.count, "\(area)")
    }
  }

  @Test("should build row ids as an element's id with a stable lowercase key")
  func shouldShapeRowIds() {
    for (area, ids) in Self.rows {
      for id in ids {
        let parts = id.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        #expect(id.hasPrefix("reader.\(area)."), "\(id)")
        #expect(parts.count == 6, "\(id)")
        #expect(parts.count > 4 && parts[4] == "row", "\(id)")
        #expect(parts.last.map { $0 == $0.lowercased() && !$0.contains(" ") && !$0.isEmpty } == true, "\(id)")
      }
      #expect(Set(ids).count == ids.count, "\(area)")
    }
  }

  @Test("should never give a row the same id as a fixed element")
  func shouldKeepRowsApartFromFixedIds() {
    let fixed = Set(BrowseAccessibilityID.fixed + UpdatesAccessibilityID.fixed + SearchAccessibilityID.fixed + SettingsAccessibilityID.fixed)
    for (_, ids) in Self.rows { #expect(fixed.isDisjoint(with: ids)) }
  }
}
