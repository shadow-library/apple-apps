#if os(iOS)
  import ShadowCore
  import ShadowUITesting
  import XCTest

  nonisolated final class NovelForgeLibraryFlows: XCTestCase {
    private static let title = "The Glass Orchard"

    @MainActor
    func testShouldStartTheFirstNovelAndKeepItAcrossARelaunch() throws {
      var launch = NovelForgeFlows.fresh
      launch.vault = .disk
      try Flow(
        id: "novelforge.library.first-novel", title: "The first novel is started from the welcome and kept on disk", app: NovelForgeFlows.app, tags: ["library"],
        launch: launch, devices: [.phone],
        steps: [
          Step("Launch for the first time", expected: "The welcome says what Novel Forge does and offers Start Writing, the demo and Continue.") { context in
            try context.waitFor(LibraryAccessibilityID.welcomeTitle)
          } assertions: { context in
            try context.requirePresent(LibraryAccessibilityID.welcomeStart, because: "the welcome starts a novel")
            try context.requirePresent(LibraryAccessibilityID.welcomeTryDemo, because: "the welcome offers the demo")
            try context.requirePresent(LibraryAccessibilityID.welcomeContinue, because: "the welcome can be passed")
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
            try context.requireAbsent(LibraryAccessibilityID.welcomeTitle, because: "Start Writing answered the welcome")
          },
          Step("Relaunch", expected: "The disk vault keeps the novel, and the welcome stays dismissed.") { context in
            try context.relaunch()
            _ = try context.requireFirst(withPrefix: NovelForgeFlows.novelRowPrefix, because: "the novel survived the relaunch")
          } assertions: { context in
            try context.requireAbsent(LibraryAccessibilityID.welcomeTitle, because: "the welcome shows only on this device's first run")
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldArchiveAndRestoreANovelFromItsContextMenu() throws {
      try Flow(
        id: "novelforge.library.archive", title: "A novel is archived and restored from the library", app: NovelForgeFlows.app, tags: ["library"],
        launch: NovelForgeFlows.drafted, devices: [.phone],
        steps: [
          Step("Open the novel's menu", expected: "A long press on the novel offers Edit, New Novel from This Story Bible and Archive.") { context in
            try context.requireFirst(withPrefix: NovelForgeFlows.novelRowPrefix, because: "the scenario's novel is listed").press(forDuration: 1.2)
            try context.waitFor(LibraryAccessibilityID.action(.archive, in: .contextMenu))
          } assertions: { context in
            try context.requirePresent(LibraryAccessibilityID.action(.edit, in: .contextMenu), because: "the menu offers Edit")
            try context.requirePresent(LibraryAccessibilityID.action(.clone, in: .contextMenu), because: "the menu offers a new novel from this one")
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

    @MainActor
    func testShouldDeleteAnArchivedNovelOnlyOnceConfirmed() throws {
      var launch = NovelForgeFlows.drafted
      launch.vault = .disk
      try Flow(
        id: "novelforge.library.delete", title: "An archived novel is deleted for good after a question", app: NovelForgeFlows.app, tags: ["library"],
        launch: launch, devices: [.phone],
        steps: [
          Step("Archive the novel", expected: "Delete is not offered before it is archived, and is afterwards.") { context in
            try context.requireFirst(withPrefix: NovelForgeFlows.novelRowPrefix, because: "the scenario's novel is listed").press(forDuration: 1.2)
            try context.waitFor(LibraryAccessibilityID.action(.archive, in: .contextMenu))
            try context.requireAbsent(LibraryAccessibilityID.action(.delete, in: .contextMenu), because: "a novel is archived before it is deleted")
            try context.tap(LibraryAccessibilityID.action(.archive, in: .contextMenu))
            try context.waitForAbsence(LibraryAccessibilityID.action(.archive, in: .contextMenu))
            try context.requireFirst(withPrefix: NovelForgeFlows.novelRowPrefix, because: "an archived novel is still listed").press(forDuration: 1.2)
            try context.waitFor(LibraryAccessibilityID.action(.delete, in: .contextMenu))
          },
          Step("Cancel the question", expected: "The app asks first, and cancelling keeps the novel.") { context in
            try context.tap(LibraryAccessibilityID.action(.delete, in: .contextMenu))
            try context.waitFor(LibraryAccessibilityID.deleteNovelConfirm)
            try context.tap(LibraryAccessibilityID.deleteNovelCancel)
            try context.waitForAbsence(LibraryAccessibilityID.deleteNovelConfirm)
          } assertions: { context in
            _ = try context.requireFirst(withPrefix: NovelForgeFlows.novelRowPrefix, because: "cancelling deletes nothing")
          },
          Step("Delete it from its page", expected: "The page closes and the library is empty.") { context in
            try context.openOverview()
            try context.tap(LibraryAccessibilityID.overviewDelete)
            try context.tap(LibraryAccessibilityID.deleteNovelConfirm)
            try context.waitFor(LibraryAccessibilityID.emptyNewNovel)
          },
          Step("Relaunch", expected: "The novel is still gone.") { context in
            try context.relaunch()
            try context.waitFor(LibraryAccessibilityID.emptyNewNovel)
          },
        ]
      ).run(in: self)
    }
  }
#endif
