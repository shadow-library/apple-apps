import ShadowCore
import ShadowUITesting
import XCTest

nonisolated final class FolioBackupFlows: XCTestCase {
  @MainActor
  func testShouldMakeListAndDeleteBackups() throws {
    let daily = Captured()
    try Flow(
      id: "folio.transfer.backups", title: "A backup is made by hand, and the daily one is listed, looked into and deleted", app: FolioFlows.app, tags: ["transfer"],
      launch: FolioFlows.workspace, coverageExemptions: .folio + .settingsTabs,
      steps: [
        Step("Open the backups", expected: "The one this device made today by itself is listed.") { context in
          try context.waitForLaunch()
          try context.openBackups()
        } assertions: { context in
          try context.requireBackups(1, because: "a device makes one backup a day")
          daily.text = String(context.first(withPrefix: FolioRow.backups).identifier.dropFirst(FolioRow.backups.count))
        },
        Step("Back up now", expected: "The system asks where to keep the file, and after a Cancel it still waits to be saved or shared.") { context in
          try context.backUpByHand()
        } assertions: { context in
          try context.requirePresent(TransferAccessibilityID.backupsSave, because: "it can be saved again")
          try context.requirePresent(TransferAccessibilityID.backupsShare, because: "it can be shared")
          try context.requireAbsent(TransferAccessibilityID.backupsSaveFailed, because: "a cancelled save is no failure")
          try context.requireAbsent(TransferAccessibilityID.backupsMissing, because: "every attachment is on this device")
        },
        Step("Look into the daily backup", expected: "It says what it holds, and that it only lists the attachments, before anything is restored.") { context in
          try context.press(TransferAccessibilityID.backupMenu(daily.text))
          try context.chooseItem(TransferAccessibilityID.backupRestore(daily.text), titled: "Restore…")
          try context.waitFor(TransferAccessibilityID.contentsDate)
          try context.reveal(TransferAccessibilityID.restoreListed)
          try context.tap(TransferAccessibilityID.restoreCancel)
        } assertions: { context in
          try context.requireAbsent(TransferAccessibilityID.contentsDate, because: "Cancel restores nothing")
        },
        Step("Delete it", expected: "It asks first, Cancel keeps the backup, and then the list is empty.") { context in
          try context.press(TransferAccessibilityID.backupMenu(daily.text))
          try context.chooseItem(TransferAccessibilityID.backupDelete(daily.text), titled: "Delete…")
          try context.decline(TransferAccessibilityID.backupsDeleteCancel, insteadOf: TransferAccessibilityID.backupsDeleteConfirm)
          try context.requireBackups(1, because: "Cancel deletes nothing")
          try context.press(TransferAccessibilityID.backupMenu(daily.text))
          try context.chooseItem(TransferAccessibilityID.backupDelete(daily.text), titled: "Delete…")
          try context.tap(TransferAccessibilityID.backupsDeleteConfirm)
        } assertions: { context in
          try context.requirePresent(TransferAccessibilityID.backupsEmpty, because: "the only backup is deleted")
        },
      ]
    ).run(in: self)
  }

  /// On disk, since a relaunch must find both the workspace and the switch as they were left.
  @MainActor
  func testShouldBackUpByItselfOnlyWhileItIsOn() throws {
    let launch = FolioFlows.launch("workspace", vault: .disk)
    try Flow(
      id: "folio.transfer.backups-automatic", title: "The daily backup is turned off and stays off, and one is made as soon as it is on again", app: FolioFlows.app,
      tags: ["transfer", "settings"], launch: launch, devices: [.phone, .pad, .mac], coverageExemptions: .folio + .settingsTabs,
      steps: [
        Step("Open the backups", expected: "The device backs up every day, and did so today.") { context in
          try context.waitForLaunch()
          try context.openBackups()
        } assertions: { context in
          try context.requireSwitch(TransferAccessibilityID.backupsAutomatic, isOn: true, because: "a device backs up by itself from the start")
          try context.requireBackups(1, because: "today's backup is made when the app starts")
        },
        Step("Turn it off and delete today's", expected: "The switch is off and no backup is left.") { context in
          try context.toggle(TransferAccessibilityID.backupsAutomatic)
          try context.requireSwitch(TransferAccessibilityID.backupsAutomatic, isOn: false, because: "it was just turned off")
          let row = try context.reveal(context.first(withPrefix: FolioRow.backups).identifier).identifier.dropFirst(FolioRow.backups.count)
          try context.press(TransferAccessibilityID.backupMenu(String(row)))
          try context.chooseItem(TransferAccessibilityID.backupDelete(String(row)), titled: "Delete…")
          try context.tap(TransferAccessibilityID.backupsDeleteConfirm)
        } assertions: { context in
          try context.requirePresent(TransferAccessibilityID.backupsEmpty, because: "the only backup is deleted")
        },
        Step("Start the app again", expected: "It is still off, and the device made no backup.") { context in
          try context.relaunch(with: launch)
          try context.waitForLaunch()
          try context.openBackups()
        } assertions: { context in
          try context.requireSwitch(TransferAccessibilityID.backupsAutomatic, isOn: false, because: "the switch is kept on this device")
          try context.requirePresent(TransferAccessibilityID.backupsEmpty, because: "nothing is backed up while it is off")
        },
        Step("Turn it on again", expected: "Today's backup is made at once.") { context in
          try context.reveal(TransferAccessibilityID.backupsAutomatic)
          try context.toggle(TransferAccessibilityID.backupsAutomatic)
        } assertions: { context in
          try context.requireSwitch(TransferAccessibilityID.backupsAutomatic, isOn: true, because: "it was just turned on")
          try context.requireBackups(1, because: "today had none yet")
          try context.requireAbsent(TransferAccessibilityID.backupsDailyFailed, because: "it was made")
        },
      ]
    ).run(in: self)
  }

  /// The second launch is another device's first start: its workspace and its settings are new, and only the file is left.
  @MainActor
  func testShouldRestoreAWorkspaceExactly() throws {
    let trip = Seeded.page("trip-plan")
    try Flow(
      id: "folio.transfer.restore-exactly", title: "A backup brings a whole workspace back on a device that never had one", app: FolioFlows.app, tags: ["transfer", "onboarding"],
      launch: FolioFlows.workspace, devices: [.phone, .pad, .mac], coverageExemptions: .folio + .settingsTabs,
      steps: [
        Step("Write a page and back up", expected: "The file is made with everything up to now.") { context in
          try context.waitForLaunch()
          try context.newPage(titled: "Boiler Service")
          try context.openBackups()
          try context.backUpByHand()
        } assertions: { context in
          try context.requireAbsent(TransferAccessibilityID.backupsMissing, because: "every attachment is in the file")
        },
        Step("Start as new and choose the backup", expected: "The workspace is empty, so it can become exactly what the file holds.") { context in
          try context.relaunch(with: FolioFlows.launch("onboarding"))
          try context.waitFor(OnboardingAccessibilityID.welcomeStart, timeout: FlowContext.launchTimeout)
          try context.press(OnboardingAccessibilityID.welcomeStart)
          try context.press(ShellAccessibilityID.syncChooserThisDevice.id)
          try context.reveal(ShellAccessibilityID.syncChooserContinue.id)
          try context.pressEnabled(ShellAccessibilityID.syncChooserContinue.id)
          try context.press(OnboardingAccessibilityID.beginningRestore)
          try context.waitFor(TransferAccessibilityID.contentsDate)
        } assertions: { context in
          try context.requirePresent(TransferAccessibilityID.restoreDestination("exactly"), because: "there is nothing it could replace")
          try context.requireAbsent(TransferAccessibilityID.restoreListed, because: "a backup made by hand holds the attachments themselves")
          try context.requireAbsent(TransferAccessibilityID.restoreMissing, because: "none was missing when it was made")
        },
        Step("Restore it", expected: "The workspace is back, with every attachment.") { context in
          try context.pressEnabled(TransferAccessibilityID.restoreConfirm)
          try context.waitFor(TransferAccessibilityID.restoreOutcome("exactly"))
        } assertions: { context in
          try context.requireAbsent(TransferAccessibilityID.restoreFailed, because: "the backup was restored")
          try context.requireAbsent(TransferAccessibilityID.restoreMissing, because: "every attachment came back")
        },
        Step("Go to the workspace", expected: "The first start is over, and the pages stand where they stood, the last one included.") { context in
          try context.tap(TransferAccessibilityID.restoreDone)
          try context.waitForLaunch()
          try context.open(.home)
        } assertions: { context in
          try context.requireAbsent(OnboardingAccessibilityID.beginningTitle, because: "a workspace with pages asks nothing")
          try context.requirePresent(FolioRow.favorite(Seeded.page("garden-redesign")), because: "Garden Redesign is a favorite again")
          for page in ["projects", "shopping-list", "house-rules", "every-block", "tasks", "people"] { try context.reveal(FolioRow.outline(Seeded.page(page))) }
          let row = context.row(withPrefix: FolioRow.outline(""), naming: "Boiler Service")
          XCTAssertTrue(row.waitForExistence(timeout: FlowContext.defaultTimeout), "the page written just before the backup is in it")
          try context.reveal(FolioRow.tag(Seeded.tag("someday")))
        },
        Step("Read a page, and its older versions", expected: "Its text and both versions came back.") { context in
          try context.openPage(trip, titled: "Trip Plan")
          try context.requireText("Friday: arrive before lunch", because: "the page keeps its text")
          try context.choosePageOption(LibraryAccessibilityID.menuHistory, titled: "Version History…")
          try context.waitFor(HistoryAccessibilityID.done)
        } assertions: { context in
          for version in ["trip-plan.named", "trip-plan.automatic"] {
            try context.requirePresent(FolioRow.version(Seeded.version(version)), because: "the versions are a part of the backup")
          }
        },
        Step("Look at a database and a page with files", expected: "The rows are there, and the picture and the file.") { context in
          try context.tap(HistoryAccessibilityID.done)
          try context.waitForAbsence(HistoryAccessibilityID.done)
          try context.openTasks()
          try context.requirePresent(FolioRow.cell("order-plants"), because: "the table has its rows")
          try context.openPage(Seeded.page("every-block"), titled: "Every Block")
          try context.reveal(BlocksAccessibilityID.part(.open, Seeded.block("every-block", "image")))
          try context.reveal(BlocksAccessibilityID.part(.open, Seeded.block("every-block", "file")))
        },
        Step("Look into the trash", expected: "What was thrown away before is in the trash, where it can still be restored.") { context in
          try context.open(.trash)
        } assertions: { context in
          try context.requirePresent(FolioRow.trash(Seeded.page("old-ideas")), because: "the trash is a part of the backup")
          try context.requirePresent(FolioRow.trashRestore(Seeded.page("old-ideas")), because: "it is still in the trash")
        },
        Step("Check the workspace and its name", expected: "Nothing is lost or out of place, and it is called what it was called.") { context in
          try context.openSettingsPage("recovery")
          try context.pressEnabled(SettingsAccessibilityID.recoveryCheck)
          try context.requirePresent(SettingsAccessibilityID.recoveryHealthy, because: "the restored workspace is whole")
          try context.openSettingsPage("general")
        } assertions: { context in
          try context.requireValue(SettingsAccessibilityID.generalName, "Willow House", because: "the settings of the workspace came back too")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldRestoreABackupAsACopy() throws {
    try Flow(
      id: "folio.transfer.restore-copy", title: "In a workspace in use a backup comes in as a copy, after a backup of what is there", app: FolioFlows.app, tags: ["transfer"],
      launch: FolioFlows.workspace, coverageExemptions: .folio + .settingsTabs, steps: FolioBackups.restoringACopy
    ).run(in: self)
  }
}

/// The steps the iPad takes too, beside its sidebar.
enum FolioBackups {
  @MainActor
  static var restoringACopy: [Step] {
    [
      Step("Back up and choose the file", expected: "The sheet says that the backup will be a copy beside what is there.") { context in
        try context.waitForLaunch()
        try context.openBackups()
        try context.requireBackups(1, because: "the device made today's")
        try context.backUpByHand()
        try context.press(TransferAccessibilityID.backupsRestore)
        try context.waitFor(TransferAccessibilityID.contentsDate)
      } assertions: { context in
        try context.requirePresent(TransferAccessibilityID.restoreDestination("copy"), because: "the workspace has pages")
      },
      Step("Think better of it", expected: "Cancel restores nothing, and the file can be chosen again.") { context in
        try context.tap(TransferAccessibilityID.restoreCancel)
        try context.waitForAbsence(TransferAccessibilityID.contentsDate)
        try context.requireBackups(1, because: "nothing was restored, so nothing was backed up before it")
        try context.press(TransferAccessibilityID.backupsRestore)
      } assertions: { context in
        try context.requirePresent(TransferAccessibilityID.restoreDestination("copy"), because: "the same file was chosen")
      },
      Step("Restore it", expected: "The copy is made, and offered to be opened.") { context in
        try context.pressEnabled(TransferAccessibilityID.restoreConfirm)
        try context.waitFor(TransferAccessibilityID.restoreOutcome("copied"))
      } assertions: { context in
        try context.requirePresent(TransferAccessibilityID.restoreOpen, because: "the folder can be opened from here")
        try context.requireAbsent(TransferAccessibilityID.restoreMissing, because: "the file holds every attachment")
      },
      Step("Open the copy", expected: "A folder named after the day of the backup holds the pages again.") { context in
        try context.tap(TransferAccessibilityID.restoreOpen)
        try context.requireValue(PageAccessibilityID.title, containing: "June 15, 2026", because: "the folder is named after the backup's day")
      } assertions: { context in
        for name in ["Home", "Projects", "Trip Plan", "Tasks"] {
          let row = context.row(withPrefix: FolioRow.folderPage(""), naming: name)
          XCTAssertTrue(row.waitForExistence(timeout: FlowContext.defaultTimeout), "\(name) came back as a copy")
        }
        XCTAssertFalse(context.exists(FolioRow.folderPage(Seeded.page("trip-plan"))), "the copy is another page than the one that was there")
      },
      Step("Look at the backups again", expected: "One was made before the restore.") { context in
        try context.openBackups()
      } assertions: { context in
        try context.requireBackups(2, because: "what was there is backed up before a restore")
      },
    ]
  }
}
