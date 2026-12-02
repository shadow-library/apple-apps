#if os(iOS)
  import ShadowCore
  import ShadowUITesting
  import XCTest

  nonisolated final class NovelForgeLibraryFlows: XCTestCase {
    private static let title = "The Glass Orchard"

    @MainActor
    func testShouldStartTheFirstNovelAndKeepItAcrossARelaunch() throws {
      try NovelForgeFlows.requirePhone()
      var launch = NovelForgeFlows.fresh
      launch.vault = .disk
      try Flow(
        id: "novelforge.library.first-novel", title: "The first novel is started from the welcome and kept on disk", app: NovelForgeFlows.app, tags: ["library"],
        launch: launch, devices: [.phone],
        steps: [
          Step("Launch into an empty library", expected: "The first-run welcome offers Start Writing, the demo and Not Now.") { context in
            try context.waitFor(LibraryAccessibilityID.welcomeStart)
          } assertions: { context in
            try context.requirePresent(LibraryAccessibilityID.welcomeTryDemo, because: "the welcome offers the demo")
            try context.requirePresent(LibraryAccessibilityID.welcomeNotNow, because: "the welcome can be dismissed")
          },
          Step("Start writing", expected: "The new novel form opens with its title field and its own Cancel and Create.") { context in
            try context.tap(LibraryAccessibilityID.welcomeStart)
            try context.waitFor(LibraryAccessibilityID.novelFormTitle)
          } assertions: { context in
            try context.requirePresent(LibraryAccessibilityID.novelFormCancel, because: "the form has its own Cancel")
            try context.requirePresent(LibraryAccessibilityID.novelFormConfirm, because: "the form has its own Create")
          },
          Step("Create the novel", expected: "The novel opens on its chat.") { context in
            try context.type(Self.title, into: LibraryAccessibilityID.novelFormTitle)
            try context.confirmSheet(LibraryAccessibilityID.novelFormConfirm)
            try context.waitFor(ChatAccessibilityID.composerMessage)
          } assertions: { context in
            try context.requireAbsent(LibraryAccessibilityID.novelFormTitle, because: "the form closed")
          },
          Step("Go back to the library", expected: "The library lists the novel and no longer shows the welcome.") { context in
            try context.goBack()
            _ = try context.requireFirst(withPrefix: NovelForgeFlows.novelRowPrefix, because: "the novel is listed")
          } assertions: { context in
            try context.requireAbsent(LibraryAccessibilityID.welcomeStart, because: "a library that has held a novel is past its welcome")
          },
          Step("Relaunch", expected: "The disk vault keeps the novel, and the welcome stays dismissed.") { context in
            try context.relaunch()
            _ = try context.requireFirst(withPrefix: NovelForgeFlows.novelRowPrefix, because: "the novel survived the relaunch")
          } assertions: { context in
            try context.requireAbsent(LibraryAccessibilityID.welcomeStart, because: "the welcome stays dismissed")
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldArchiveAndRestoreANovelFromItsContextMenu() throws {
      try NovelForgeFlows.requirePhone()
      try Flow(
        id: "novelforge.library.archive", title: "A novel is archived and restored from the library", app: NovelForgeFlows.app, tags: ["library"],
        launch: NovelForgeFlows.drafted, devices: [.phone],
        steps: [
          Step("Open the novel's menu", expected: "A long press on the novel offers Edit, Clone and Archive.") { context in
            try context.requireFirst(withPrefix: NovelForgeFlows.novelRowPrefix, because: "the scenario's novel is listed").press(forDuration: 1.2)
            try context.waitFor(LibraryAccessibilityID.action(.archive, in: .contextMenu))
          } assertions: { context in
            try context.requirePresent(LibraryAccessibilityID.action(.edit, in: .contextMenu), because: "the menu offers Edit")
            try context.requirePresent(LibraryAccessibilityID.action(.clone, in: .contextMenu), because: "the menu offers Clone")
          },
          Step("Archive it", expected: "The novel stays listed, now under Archived, and its menu offers Restore.") { context in
            try context.tap(LibraryAccessibilityID.action(.archive, in: .contextMenu))
            try context.waitForAbsence(LibraryAccessibilityID.action(.archive, in: .contextMenu))
            try context.requireFirst(withPrefix: NovelForgeFlows.novelRowPrefix, because: "an archived novel is still listed").press(forDuration: 1.2)
            try context.waitFor(LibraryAccessibilityID.action(.restore, in: .contextMenu))
          } assertions: { context in
            try context.requireAbsent(LibraryAccessibilityID.action(.archive, in: .contextMenu), because: "an archived novel is restored, not archived again")
          },
          Step("Restore it", expected: "The menu offers Archive again.") { context in
            try context.tap(LibraryAccessibilityID.action(.restore, in: .contextMenu))
            try context.waitForAbsence(LibraryAccessibilityID.action(.restore, in: .contextMenu))
            try context.requireFirst(withPrefix: NovelForgeFlows.novelRowPrefix, because: "the restored novel is listed").press(forDuration: 1.2)
            try context.waitFor(LibraryAccessibilityID.action(.archive, in: .contextMenu))
          } assertions: { context in
            try context.requireAbsent(LibraryAccessibilityID.action(.restore, in: .contextMenu), because: "the novel is no longer archived")
          },
        ]
      ).run(in: self)
    }
  }
#endif
