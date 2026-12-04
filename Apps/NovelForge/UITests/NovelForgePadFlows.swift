#if os(iOS)
  import ShadowCore
  import ShadowUITesting
  import XCTest

  nonisolated final class NovelForgePadFlows: XCTestCase {
    @MainActor
    func testShouldReachANovelAndItsChatInTheThreeColumnsInPortrait() throws {
      try Self.threeColumns(.portrait).run(in: self)
    }

    @MainActor
    func testShouldReachANovelAndItsChatInTheThreeColumnsInLandscape() throws {
      try Self.threeColumns(.landscape).run(in: self)
    }

    /// The split view's own toggle carries no identifier.
    private static let systemSidebarToggle: [CoverageExemption] = [.label("Hide Sidebar"), .label("Show Sidebar")]

    @MainActor
    private static func threeColumns(_ orientation: UITestOrientation) -> Flow {
      Flow(
        id: "novelforge.pad.three-columns-\(orientation.rawValue)", title: "The iPad's three columns reach a novel and its chat (\(orientation.rawValue))",
        app: NovelForgeFlows.app, tags: ["pad", "library"], launch: NovelForgeFlows.drafted, devices: [.pad], orientation: orientation,
        coverageExemptions: Self.systemSidebarToggle,
        steps: [
          Step("Launch into the library", expected: "The library column lists the scenario's novel, ready to tap without opening the sidebar first.") { context in
            let row = try context.requireFirst(withPrefix: NovelForgeFlows.novelRowPrefix, because: "the library lists the novel")
            try context.waitUntil("the novel's row to be hittable") { row.isHittable }
          },
          Step("Open the novel", expected: "Its overview fills the detail and its sections, the chat among them, can be tapped beside it.") { context in
            try context.tapFirst(withPrefix: NovelForgeFlows.novelRowPrefix, because: "the library lists the novel")
            try context.waitFor(LibraryAccessibilityID.overviewTile(.drafted))
          } assertions: { context in
            let chat = try context.waitFor(NavigationAccessibilityID.sectionRow("chat"))
            try context.waitUntil("the chat's section row to be hittable, not covered by the library") { chat.isHittable }
          },
          Step("Open its chat", expected: "The chat's composer shows in the detail.") { context in
            try context.tap(NavigationAccessibilityID.sectionRow("chat"))
            try context.waitFor(ChatAccessibilityID.composerMessage)
          },
        ])
    }
  }
#endif
