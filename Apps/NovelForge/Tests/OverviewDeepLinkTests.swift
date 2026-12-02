import Foundation
import NovelForgeCore
import SwiftUI
import Testing

@testable import NovelForge

@MainActor
@Suite("Overview deep links", TestTimeLimit.standard)
struct OverviewDeepLinkTests {
  private func tile(_ derived: Derived<Int>, deepLink: (Int) -> StatTile.Opening?) -> StatTile {
    StatTile(Text(verbatim: "Next"), identifier: LibraryAccessibilityID.overviewTile(.nextChapter), derived, opens: .reader, deepLink: deepLink, value: { Text(verbatim: "\($0)") })
  }

  @Test("should open the route of the value when it is available")
  func opensRoute() {
    let navigator = NovelNavigator(novel: UUID())
    let tile = tile(.available(7)) { .route(.reader, ReaderRoute.chapter($0)) }

    tile.opening?.perform(navigator)

    #expect(navigator.section == .reader)
    #expect(navigator.paths[.reader]?.count == 1)
  }

  @Test("should fall back to the section, routing nothing, when the value is unavailable or has no route")
  func fallsBackToSection() throws {
    let openings = [tile(.unavailable([])) { .route(.reader, ReaderRoute.chapter($0)) }.opening, tile(.available(1)) { _ in nil }.opening]
    for opening in openings {
      let navigator = NovelNavigator(novel: UUID())
      try #require(opening).perform(navigator)
      #expect(navigator.section == .reader)
      #expect(navigator.paths[.reader] == nil)
    }
  }

  @Test("should stack the route above the section in compact, and only the section when it falls back")
  func stacksTheRouteInCompact() throws {
    let routed = NovelNavigator(novel: UUID(), layout: .compact)
    try #require(tile(.available(7)) { .route(.reader, ReaderRoute.chapter($0)) }.opening).perform(routed)
    let fallback = NovelNavigator(novel: UUID(), layout: .compact)
    try #require(tile(.unavailable([])) { .route(.reader, ReaderRoute.chapter($0)) }.opening).perform(fallback)

    #expect(routed.section == .reader && fallback.section == .reader)
    #expect(fallback.compactPath.count > 1)
    #expect(routed.compactPath.count == fallback.compactPath.count + 1)
  }

  @Test("should replace the section's path with the route rather than stack on it")
  func replacesPath() {
    let navigator = NovelNavigator(novel: UUID())
    navigator.open(.story, StoryRoute.volume("a"))

    StatTile.Opening.route(.story, StoryRoute.volume("b")).perform(navigator)

    #expect(navigator.paths[.story]?.count == 1)
  }
}
