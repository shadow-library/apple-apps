import ShadowCore
import ShadowUITesting
import XCTest

extension FlowContext {
  /// The system's save panel, which the app cannot identify: a sheet of the window on the Mac and the document picker on iOS.
  func cancelSavePanel(file: StaticString = #filePath, line: UInt = #line) throws {
    let cancel = device.choose(phone: app.navigationBars.buttons["Cancel"], mac: app.sheets.buttons["Cancel"]).firstMatch
    guard cancel.waitForExistence(timeout: Self.defaultTimeout) else { throw FlowExpectationFailure("The system's save panel did not open", file: file, line: line) }
    cancel.tapOrClick()
    try waitUntil("the system's save panel to close", file: file, line: line) { !cancel.exists }
  }

  /// On an iPhone the button that makes a page offers the import when it is held; the start page of an iPad and a Mac has a button for it.
  func openImport(file: StaticString = #filePath, line: UInt = #line) throws {
    try open(.home, file: file, line: line)
    if isPhone {
      try openMenu(of: LibraryAccessibilityID.sidebarNew, file: file, line: line)
      try chooseItem(LibraryAccessibilityID.newMenuImport, file: file, line: line)
    } else {
      uncover()
      try press(LibraryAccessibilityID.homeImport, file: file, line: line)
    }
    try waitFor(ImportAccessibilityID.chooseFolder, file: file, line: line)
  }

  /// The backups, wherever the settings stand: they stay open on the Mac beside the other windows, and in an iPhone's last tab.
  func openBackups(file: StaticString = #filePath, line: UInt = #line) throws {
    if isPhone { try tap(AppAccessibilityID.tab("settings"), file: file, line: line) }
    if element(TransferAccessibilityID.backupsRestore).waitForExistence(timeout: 2) { return }
    try openSettingsPage("data", file: file, line: line)
    try press(SettingsAccessibilityID.link("backups"), file: file, line: line)
    try waitFor(TransferAccessibilityID.backupsRestore, file: file, line: line)
  }

  /// Makes a backup by hand. The app keeps the file for a restore as if it had been saved (`FolioUITestBackupFile`), since no flow can drive the system's panel to a folder.
  func backUpByHand(file: StaticString = #filePath, line: UInt = #line) throws {
    try press(TransferAccessibilityID.backupsBackUp, file: file, line: line)
    try cancelSavePanel(file: file, line: line)
    try waitFor(TransferAccessibilityID.backupsReady, file: file, line: line)
  }

  /// The backups this device keeps by itself. They end the page, whose last rows iOS builds only near the screen.
  func requireBackups(_ count: Int, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try reveal(TransferAccessibilityID.backupsAutomatic, file: file, line: line)
    #if os(iOS)
      for _ in 0..<3 where identifiers(withPrefix: FolioRow.backups).count < count { app.swipeUp() }
    #endif
    try requireCount(count, withPrefix: FolioRow.backups, because: reason, file: file, line: line)
  }

  /// Chooses a format in the open export sheet, which starts with the last one that was used.
  func chooseFormat(_ kind: String, among kinds: [String], file: StaticString = #filePath, line: UInt = #line) throws {
    guard let index = kinds.firstIndex(of: kind) else { throw FlowExpectationFailure("“\(kind)” is no format of this export", file: file, line: line) }
    try waitFor(TransferAccessibilityID.exportFormat, file: file, line: line)
    if !exists(TransferAccessibilityID.exportSummary(kind)) {
      try chooseOption(TransferAccessibilityID.exportFormatOption(kind), at: index, of: TransferAccessibilityID.exportFormat, file: file, line: line)
    }
    try requirePresent(TransferAccessibilityID.exportSummary(kind), because: "the chosen format says what it keeps", file: file, line: line)
  }

  /// Makes the file, which then waits to be saved, shared or looked at. Making a PDF of a whole workspace takes a while.
  func makeFile(_ kind: String, named name: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try pressEnabled(TransferAccessibilityID.exportConfirm, file: file, line: line)
    try waitFor(TransferAccessibilityID.exportReady(kind), timeout: 90, file: file, line: line)
    try requireValue(TransferAccessibilityID.exportReady(kind), containing: name, because: "the file is named after what is in it", file: file, line: line)
  }

  /// What a finished file offers. Only one that the system can show has a preview.
  func requireFinishedFile(canBeShown: Bool, file: StaticString = #filePath, line: UInt = #line) throws {
    try requirePresent(TransferAccessibilityID.exportSave, because: "it can be saved", file: file, line: line)
    try requirePresent(TransferAccessibilityID.exportShare, because: "it can be shared", file: file, line: line)
    if canBeShown {
      try requirePresent(TransferAccessibilityID.exportPreview, because: "the system can show it", file: file, line: line)
    } else {
      try requireAbsent(TransferAccessibilityID.exportPreview, because: "the system cannot show it", file: file, line: line)
    }
    try requireAbsent(TransferAccessibilityID.exportMissing, because: "every attachment is on this device", file: file, line: line)
  }

  /// Says no to a question. The Mac draws its Cancel. A question that iOS draws beside what it is about may have none, and there a tap outside it is the no.
  func decline(_ cancel: String, insteadOf confirm: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitFor(confirm, file: file, line: line)
    #if os(iOS)
      let button = element(cancel)
      if button.waitForExistence(timeout: 2), button.isHittable { button.tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)).tap() }
    #else
      try tap(cancel, file: file, line: line)
    #endif
    try waitForAbsence(confirm, file: file, line: line)
  }

  func closeExport(file: StaticString = #filePath, line: UInt = #line) throws {
    try tap(TransferAccessibilityID.exportDone, file: file, line: line)
    try waitForAbsence(TransferAccessibilityID.exportDone, file: file, line: line)
  }
}
