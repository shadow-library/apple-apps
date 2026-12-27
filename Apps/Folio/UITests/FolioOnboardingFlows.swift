import ShadowCore
import ShadowUITesting
import XCTest

nonisolated final class FolioOnboardingFlows: XCTestCase {
  /// On disk, since a relaunch must find the answer and the pages.
  @MainActor private static let launch = FolioFlows.launch("onboarding", vault: .disk)

  @MainActor
  func testShouldBeginWithTheStarterPages() throws {
    try Flow(
      id: "folio.onboarding.starter", title: "The first start keeps the workspace on this device, adds the starter pages and is never asked again", app: FolioFlows.app,
      tags: ["onboarding", "smoke"], launch: Self.launch, coverageExemptions: .folio,
      steps: Self.reachBeginning + [
        Step("Take the starter pages", expected: "The workspace opens at its welcome page.") { context in
          try context.press(OnboardingAccessibilityID.beginningStarter)
        } assertions: { context in
          try context.requireValue(PageAccessibilityID.title, "Welcome to Your Workspace", because: "the starter's first page opens")
          try context.requireText("This page is yours to try things on", because: "it says what it is for")
        },
        Step("Start the app again", expected: "It opens the workspace, with its pages, and asks nothing.") { context in
          try context.relaunch(with: Self.launch)
          try context.waitForLaunch()
        } assertions: { context in
          try context.requireAbsent(OnboardingAccessibilityID.welcomeStart, because: "the first start is over")
          try context.open(.home)
          XCTAssertTrue(context.row(withPrefix: FolioRow.outline(""), naming: "Tasks").waitForExistence(timeout: FlowContext.defaultTimeout), "the starter's tasks are in the list")
          XCTAssertTrue(context.row(withPrefix: FolioRow.outline(""), naming: "Welcome to Your Workspace").exists, "the starter's page is in the list")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldBeginEmptyWithAPageOfOnesOwn() throws {
    try Flow(
      id: "folio.onboarding.empty", title: "The first start can add nothing, and the first page is the owner's", app: FolioFlows.app, tags: ["onboarding"],
      launch: Self.launch, coverageExemptions: .folio,
      steps: Self.reachBeginning + [
        Step("Go back to the storage and on again", expected: "The choice of the storage is asked again, and the ways to begin after it.") { context in
          try context.press(OnboardingAccessibilityID.beginningBack)
          try context.press(ShellAccessibilityID.syncChooserThisDevice.id)
          try context.reveal(ShellAccessibilityID.syncChooserContinue.id)
          try context.pressEnabled(ShellAccessibilityID.syncChooserContinue.id)
        } assertions: { context in
          try context.requirePresent(OnboardingAccessibilityID.beginningEmpty, because: "a workspace can begin empty")
        },
        Step("Start empty", expected: "The workspace has no pages and offers to make the first one.") { context in
          try context.press(OnboardingAccessibilityID.beginningEmpty)
          try context.waitForLaunch()
        } assertions: { context in
          try context.requirePresent(LibraryAccessibilityID.sidebarFirstPage, because: "nothing was added")
        },
        Step("Make the first page", expected: "It opens without a title and takes the one that is typed.") { context in
          try context.press(LibraryAccessibilityID.sidebarFirstPage)
          try context.type("Notes", into: PageAccessibilityID.title)
        } assertions: { context in
          try context.requireValue(PageAccessibilityID.title, "Notes", because: "it was typed")
        },
      ]
    ).run(in: self)
  }

  /// Every way to begin follows the choice of a storage. Under a UI test no storage can be connected, so the cards say why and take no tap.
  @MainActor
  private static var reachBeginning: [Step] {
    [
      Step("Launch for the first time", expected: "The app says what it is and offers to start.") { context in
        try context.waitFor(OnboardingAccessibilityID.welcomeStart, timeout: FlowContext.launchTimeout)
      } assertions: { context in
        try context.requirePresent(OnboardingAccessibilityID.welcomeTitle, because: "the welcome has a title")
      },
      Step("Get started", expected: "The storages are listed, and this device, the only one a test can use, is chosen already.") { context in
        try context.tap(OnboardingAccessibilityID.welcomeStart)
        try context.reveal(ShellAccessibilityID.syncChooserOtherStorage.id)
        try context.tap(ShellAccessibilityID.syncChooserOtherStorage.id)
      } assertions: { context in
        for storage in ["iCloud", "oneDrive", "googleDrive", "localFolder", "s3"] {
          let card = ShellAccessibilityID.syncChooserStorage.row(storage)
          try context.requirePresent(card, because: "\(storage) is one of the storages")
          XCTAssertFalse(context.element(card).isEnabled, "\(storage) cannot be connected in a UI test")
        }
        try context.requirePresent(ShellAccessibilityID.syncChooserContinue.id, because: "the page goes on from there")
        XCTAssertTrue(context.element(ShellAccessibilityID.syncChooserContinue.id).isEnabled, "This Device Only is chosen where no storage can be connected")
      },
      Step("Keep it on this device", expected: "The ways to begin are offered.") { context in
        try context.press(ShellAccessibilityID.syncChooserThisDevice.id)
        try context.reveal(ShellAccessibilityID.syncChooserContinue.id)
        try context.pressEnabled(ShellAccessibilityID.syncChooserContinue.id)
      } assertions: { context in
        try context.requirePresent(OnboardingAccessibilityID.beginningTitle, because: "an empty workspace asks how it begins")
        for way in [OnboardingAccessibilityID.beginningStarter, OnboardingAccessibilityID.beginningEmpty, OnboardingAccessibilityID.beginningImport] {
          try context.requirePresent(way, because: "it is a way to begin")
        }
        try context.requirePresent(OnboardingAccessibilityID.beginningRestore, because: "a backup can be opened here")
      },
    ]
  }
}
