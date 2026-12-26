#if os(iOS)
  import ShadowCore
  import ShadowUITesting
  import XCTest

  /// What a flow types for the private catalogs ReaderCore's `ReaderUITestPrivateCatalogs` answers; every name, key and token is made up.
  private enum ReaderPrivateCatalogs {
    static let r2Name = "Sample R2 Catalog"
    static let r2Address = "https://0123456789abcdef0123456789abcdef.r2.cloudflarestorage.com/sample-novels/library/"
    static let account = "0123456789abcdef0123456789abcdef"
    static let bucket = "sample-novels"
    static let keyID = "made-up-key-id-00000000000000001"
    static let secret = "made-up-secret-access-key"
    static let refusedKeyID = "made-up-key-id-00000000000000002"

    static let gitHubName = "Sample GitHub Catalog"
    static let owner = "sample-owner"
    static let repository = "sample-novels"
    static let token = "made-up-github-token"
    static let refusedToken = "refused-github-token"

    static let folder = "library"
    static let gitHubAddress = "https://github.com/sample-owner/sample-novels/tree/main/library/"

    static let webAddress = "https://catalog.example.org/reader-uitest/"
    static let absentAddress = "https://nowhere.example.org/"
    static let webToken = "made-up-web-token"
  }

  extension FlowContext {
    fileprivate func openAddCatalog() throws {
      try open("settings")
      try tap(SettingsAccessibilityID.sources)
      try tap(SettingsAccessibilityID.sourcesAdd)
      try waitFor(SettingsAccessibilityID.addAddress)
    }

    /// The location is a segmented control, and a menu at accessibility text sizes.
    fileprivate func chooseLocation(_ index: Int, option: String) throws {
      try reveal(SettingsAccessibilityID.addAccess, maximumScrolls: 40)
      guard app.segmentedControls[SettingsAccessibilityID.addAccess].exists else {
        try tap(SettingsAccessibilityID.addAccess)
        return try tapMenuItem(SettingsAccessibilityID.addAccessOption(option))
      }
      try chooseSegment(index, of: SettingsAccessibilityID.addAccess)
    }

    fileprivate func choose(_ option: String, from menu: String) throws {
      try reveal(menu)
      try tap(menu)
      try tapMenuItem(option)
    }

    fileprivate func chooseCloudflare() throws {
      try chooseLocation(1, option: "s3")
      try choose(SettingsAccessibilityID.addProviderOption("cloudflare"), from: SettingsAccessibilityID.addProvider)
      try waitFor(SettingsAccessibilityID.addAccount)
    }

    /// Taps the first field, then lets the keyboard's Next key find the others, each of which must come clear of the keyboard by itself.
    fileprivate func fill(_ entries: KeyValuePairs<String, String>, file: StaticString = #filePath, line: UInt = #line) throws {
      guard let first = entries.first, let last = entries.last else { return }
      try revealAboveKeyboard(first.key)
      try tap(first.key)
      for (identifier, text) in entries {
        try waitUntil("“\(identifier)” to take the keyboard, clear of it", file: file, line: line) {
          self.element(identifier).value(forKey: "hasKeyboardFocus") as? Bool == true && self.isAboveKeyboard(self.element(identifier))
        }
        app.typeText(identifier == last.key ? text : text + "\n")
      }
    }

    /// iOS draws the keyboard's rounded top above the frame it reports.
    private func isAboveKeyboard(_ element: XCUIElement) -> Bool {
      let keyboard = app.keyboards.firstMatch
      return !keyboard.exists || element.frame.maxY <= keyboard.frame.minY - 17
    }

    /// A field `reveal` counts as clear can still be under the keyboard's rounded top and not take the tap.
    private func revealAboveKeyboard(_ identifier: String) throws {
      let field = try reveal(identifier)
      let keyboard = app.keyboards.firstMatch
      guard keyboard.exists, field.frame.maxY > keyboard.frame.minY - 30 else { return }
      let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 10, dy: keyboard.frame.minY - 60))
      start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -120)), withVelocity: .slow, thenHoldForDuration: 0.1)
    }

    /// iOS shows its “Save Password?” offer from another process, outside the app's elements, a moment after a secret field goes; all a flow sees is that
    /// it covers the app. Saving would put the secret in iCloud Keychain, which the app says never happens.
    fileprivate func requireNoPasswordOffer(file: StaticString = #filePath, line: UInt = #line) throws {
      RunLoop.current.run(until: Date().addingTimeInterval(6))
      guard app.navigationBars.buttons.firstMatch.isHittable else {
        throw FlowExpectationFailure("Something covers the app once a secret field is gone, as iOS’s “Save Password?” offer does", file: file, line: line)
      }
    }

    fileprivate func swipeSheetAway() throws {
      let title = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.13))
      title.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)), withVelocity: .fast, thenHoldForDuration: 0)
      try waitForAbsence(SettingsAccessibilityID.addConfirm)
    }

    fileprivate func fillR2(keyID: String) throws {
      try fill([
        SettingsAccessibilityID.addAccount: ReaderPrivateCatalogs.account, SettingsAccessibilityID.addBucket: ReaderPrivateCatalogs.bucket,
        SettingsAccessibilityID.addFolder: ReaderPrivateCatalogs.folder, SettingsAccessibilityID.addKeyID: keyID,
        SettingsAccessibilityID.addSecret: ReaderPrivateCatalogs.secret,
      ])
    }

    fileprivate func fillGitHub(token: String) throws {
      try fill([
        SettingsAccessibilityID.addOwner: ReaderPrivateCatalogs.owner, SettingsAccessibilityID.addRepository: ReaderPrivateCatalogs.repository,
        SettingsAccessibilityID.addBranch: "", SettingsAccessibilityID.addFolder: ReaderPrivateCatalogs.folder, SettingsAccessibilityID.addToken: token,
      ])
    }

    fileprivate func testConnection(expecting answer: String) throws {
      try reveal(SettingsAccessibilityID.addTest)
      try tap(SettingsAccessibilityID.addTest)
      try waitFor(answer)
      try waitUntil("the keyboard to go and the whole answer, or its start, to show") {
        let (shown, frame) = (self.app.frame, self.element(answer).frame)
        return !self.app.keyboards.firstMatch.exists && frame.minY >= shown.minY + 100 && (frame.maxY <= shown.maxY || frame.minY <= shown.midY / 2)
      }
    }

    fileprivate func openCatalog(named name: String) throws {
      let rows = NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "\(SettingsAccessibilityID.sourceRowBase).row.", name)
      let row = app.descendants(matching: .any).matching(rows).firstMatch
      try waitUntil("the catalog “\(name)” to be listed") { row.exists && row.isHittable }
      row.tap()
      try waitFor(SettingsAccessibilityID.sourceName)
    }

    fileprivate func requireEnabled(_ identifier: String, _ isEnabled: Bool, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
      try waitUntil("“\(identifier)” to be \(isEnabled ? "enabled" : "disabled") (\(reason))", file: file, line: line) { self.element(identifier).isEnabled == isEnabled }
    }

    fileprivate func requireLabel(_ identifier: String, contains text: String, file: StaticString = #filePath, line: UInt = #line) throws {
      try waitUntil("“\(identifier)” to read “\(text)”", file: file, line: line) { self.element(identifier).label.contains(text) }
    }

    fileprivate func requireValue(_ identifier: String, _ text: String, file: StaticString = #filePath, line: UInt = #line) throws {
      try waitUntil("“\(identifier)” to hold “\(text)”", file: file, line: line) { self.element(identifier).value as? String == text }
    }

    fileprivate func requireCode(_ code: String, in callout: String, file: StaticString = #filePath, line: UInt = #line) throws {
      let coded = element(callout).descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", code)).firstMatch
      try waitUntil("“\(callout)” to carry the code \(code)", file: file, line: line) { coded.exists }
    }
  }

  nonisolated final class ReaderR2CatalogFlows: XCTestCase {
    @MainActor
    func testShouldAddAnR2Catalog() throws {
      try Flow(
        id: "reader.private.r2", title: "A private Cloudflare R2 catalog is tested, added and opened with its keys", app: ReaderFlows.app, tags: ["catalog", "private"],
        launch: ReaderFlows.empty, devices: [.phone],
        steps: [
          Step("Add Catalog", expected: "The sheet offers a web address, S3 storage or GitHub, and asks for a web address first.") { context in
            try context.openAddCatalog()
          } assertions: { context in
            try context.requireEnabled(SettingsAccessibilityID.addTest, false, because: "there is no address yet")
          },
          Step("Choose S3 storage and Cloudflare R2", expected: "The form asks for the account, jurisdiction, bucket, folder and both keys.") { context in
            try context.chooseCloudflare()
          } assertions: { context in
            try context.requirePresent(SettingsAccessibilityID.addJurisdiction, because: "an R2 bucket may belong to a jurisdiction")
            try context.requireAbsent(SettingsAccessibilityID.addRegion, because: "R2 signs every request for one region")
          },
          Step("See what is still needed", expected: "Under the disabled Test Connection, the sheet names the account, the bucket and both keys.") { context in
            try context.reveal(SettingsAccessibilityID.addStillNeeded)
          } assertions: { context in
            try context.requireEnabled(SettingsAccessibilityID.addTest, false, because: "nothing is filled in")
          },
          Step("Fill in the account, bucket and folder", expected: "The three fields show what was typed, the folder’s above the keyboard.") { context in
            try context.fill([
              SettingsAccessibilityID.addAccount: ReaderPrivateCatalogs.account, SettingsAccessibilityID.addBucket: ReaderPrivateCatalogs.bucket,
              SettingsAccessibilityID.addFolder: ReaderPrivateCatalogs.folder,
            ])
          } assertions: { context in
            try context.requireEnabled(SettingsAccessibilityID.addTest, false, because: "the keys are still needed")
          },
          Step("Fill in the keys", expected: "Nothing more is needed. iOS leaves secret fields, and the keyboard under them, out of captures.") { context in
            try context.fill([SettingsAccessibilityID.addKeyID: ReaderPrivateCatalogs.keyID, SettingsAccessibilityID.addSecret: ReaderPrivateCatalogs.secret])
          } assertions: { context in
            try context.requireAbsent(SettingsAccessibilityID.addStillNeeded, because: "everything needed is filled in")
            try context.requireAbsent(SettingsAccessibilityID.addKeyIDHint, because: "the key id is as long as Cloudflare’s")
            try context.requireEnabled(SettingsAccessibilityID.addConfirm, false, because: "the catalog has not answered yet")
          },
          Step("Test the connection", expected: "The bucket answers to the signed request and the sheet names the catalog.") { context in
            try context.testConnection(expecting: SettingsAccessibilityID.addTestResult)
          } assertions: { context in
            try context.requireEnabled(SettingsAccessibilityID.addConfirm, true, because: "the test passed")
          },
          Step("Read the end of the sheet", expected: "The answer, the name offered for the catalog and where keys are kept.") { context in
            try context.reveal(SettingsAccessibilityID.addPrivacy)
          },
          Step("Add it", expected: "The sheet closes and Sources lists the catalog as private.") { context in
            try context.confirmSheet(SettingsAccessibilityID.addConfirm)
            try context.waitForAbsence(SettingsAccessibilityID.addConfirm)
          } assertions: { context in
            try context.requireNoPasswordOffer()
          },
          Step("Open its page", expected: "The page names the provider, bucket and folder, shows the whole address, and says that keys are saved on this device.") { context in
            try context.openCatalog(named: ReaderPrivateCatalogs.r2Name)
            try context.reveal(SettingsAccessibilityID.sourceTokenStatus)
          } assertions: { context in
            try context.requirePresent(SettingsAccessibilityID.sourceProvider("cloudflare"), because: "the address names an R2 bucket")
            try context.requireLabel(SettingsAccessibilityID.sourceBucket, contains: ReaderPrivateCatalogs.bucket)
            try context.requireLabel(SettingsAccessibilityID.sourceFolder, contains: ReaderPrivateCatalogs.folder)
            try context.requireLabel(SettingsAccessibilityID.sourceAddress, contains: ReaderPrivateCatalogs.r2Address)
            try context.requirePresent(SettingsAccessibilityID.sourceSaveKeys, because: "the catalog is read with keys")
            try context.requireAbsent(SettingsAccessibilityID.sourceElsewhere, because: "the keys were saved for this address")
          },
          Step("Refresh it", expected: "The catalog answers to the saved keys, so the page counts its novels.") { context in
            try context.reveal(SettingsAccessibilityID.sourceRefresh)
            try context.tap(SettingsAccessibilityID.sourceRefresh)
            try context.waitFor(SettingsAccessibilityID.sourceCount)
          } assertions: { context in
            try context.requireAbsent(SettingsAccessibilityID.sourceRefreshFailure, because: "the saved keys open the bucket")
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldNameAKeyR2Refuses() throws {
      try Flow(
        id: "reader.private.r2-refused", title: "A key Cloudflare R2 does not know is refused by name", app: ReaderFlows.app, tags: ["catalog", "private"],
        launch: ReaderFlows.empty, devices: [.phone],
        steps: [
          Step("Test with a wrong key", expected: "The sheet says the storage service does not recognize the key.") { context in
            try context.openAddCatalog()
            try context.chooseCloudflare()
            try context.fillR2(keyID: ReaderPrivateCatalogs.refusedKeyID)
            try context.testConnection(expecting: SettingsAccessibilityID.addTestFailure)
            try context.reveal(SettingsAccessibilityID.addTestFailure)
          } assertions: { context in
            try context.requireCode("catalog.key_rejected", in: SettingsAccessibilityID.addTestFailure)
            try context.requireEnabled(SettingsAccessibilityID.addConfirm, false, because: "the test failed")
          },
          Step("Close the sheet", expected: "Sources is still empty, and the key is offered to nothing else on the device.") { context in
            try context.tap(SettingsAccessibilityID.addCancel)
            try context.waitFor(SettingsAccessibilityID.sourcesEmpty)
          } assertions: { context in
            try context.requireNoPasswordOffer()
          },
        ]
      ).run(in: self)
    }
  }

  nonisolated final class ReaderGitHubCatalogFlows: XCTestCase {
    @MainActor
    func testShouldAddAGitHubCatalog() throws {
      try Flow(
        id: "reader.private.github", title: "A catalog in a private GitHub repository is tested, added and opened with its token", app: ReaderFlows.app,
        tags: ["catalog", "private"], launch: ReaderFlows.empty, devices: [.phone],
        steps: [
          Step("Choose GitHub", expected: "The form asks for the owner, repository, branch, folder and token, with main filled in as the branch.") { context in
            try context.openAddCatalog()
            try context.chooseLocation(2, option: "github")
            try context.waitFor(SettingsAccessibilityID.addOwner)
          } assertions: { context in
            try context.requireEnabled(SettingsAccessibilityID.addTest, false, because: "nothing is filled in")
          },
          Step("See what is still needed", expected: "Under the disabled Test Connection, the sheet names the owner, the repository and the token.") { context in
            try context.reveal(SettingsAccessibilityID.addStillNeeded)
          },
          Step("Fill in the form", expected: "The fields show what was typed. iOS leaves the secret field, and the keyboard under it, out of captures.") { context in
            try context.fillGitHub(token: ReaderPrivateCatalogs.token)
          } assertions: { context in
            try context.requireAbsent(SettingsAccessibilityID.addStillNeeded, because: "everything needed is filled in")
            try context.requireEnabled(SettingsAccessibilityID.addConfirm, false, because: "the catalog has not answered yet")
          },
          Step("Test the connection", expected: "GitHub answers to the token and the sheet names the catalog.") { context in
            try context.testConnection(expecting: SettingsAccessibilityID.addTestResult)
          } assertions: { context in
            try context.requireEnabled(SettingsAccessibilityID.addConfirm, true, because: "the test passed")
          },
          Step("Add it", expected: "The sheet closes and Sources lists the catalog as private.") { context in
            try context.confirmSheet(SettingsAccessibilityID.addConfirm)
            try context.waitForAbsence(SettingsAccessibilityID.addConfirm)
          } assertions: { context in
            try context.requireNoPasswordOffer()
          },
          Step("Open its page", expected: "The page shows the repository’s address, and that a token is saved on this device.") { context in
            try context.openCatalog(named: ReaderPrivateCatalogs.gitHubName)
            try context.reveal(SettingsAccessibilityID.sourceTokenStatus)
          } assertions: { context in
            try context.requireLabel(SettingsAccessibilityID.sourceRepository, contains: "\(ReaderPrivateCatalogs.owner)/\(ReaderPrivateCatalogs.repository)")
            try context.requireLabel(SettingsAccessibilityID.sourceBranch, contains: "main")
            try context.requireLabel(SettingsAccessibilityID.sourceFolder, contains: ReaderPrivateCatalogs.folder)
            try context.requireLabel(SettingsAccessibilityID.sourceAddress, contains: ReaderPrivateCatalogs.gitHubAddress)
            try context.requirePresent(SettingsAccessibilityID.sourceSaveToken, because: "the catalog is read with a token")
            try context.requireAbsent(SettingsAccessibilityID.sourceAccess, because: "GitHub takes a token only")
          },
          Step("Refresh it", expected: "GitHub answers to the saved token, so the page counts the novels.") { context in
            try context.reveal(SettingsAccessibilityID.sourceRefresh)
            try context.tap(SettingsAccessibilityID.sourceRefresh)
            try context.waitFor(SettingsAccessibilityID.sourceCount)
          } assertions: { context in
            try context.requireAbsent(SettingsAccessibilityID.sourceRefreshFailure, because: "the saved token opens the repository")
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldNameATokenGitHubRefuses() throws {
      try Flow(
        id: "reader.private.github-refused", title: "A token GitHub does not accept is refused by name", app: ReaderFlows.app, tags: ["catalog", "private"],
        launch: ReaderFlows.empty, devices: [.phone],
        steps: [
          Step("Paste the repository’s address", expected: "The address comes apart into the owner, repository, branch and folder.") { context in
            try context.openAddCatalog()
            try context.chooseLocation(2, option: "github")
            try context.fill([SettingsAccessibilityID.addRepository: ReaderPrivateCatalogs.gitHubAddress, SettingsAccessibilityID.addBranch: ""])
          } assertions: { context in
            try context.requireValue(SettingsAccessibilityID.addOwner, ReaderPrivateCatalogs.owner)
            try context.requireValue(SettingsAccessibilityID.addRepository, ReaderPrivateCatalogs.repository)
            try context.requireValue(SettingsAccessibilityID.addBranch, "main")
            try context.requireValue(SettingsAccessibilityID.addFolder, ReaderPrivateCatalogs.folder)
          },
          Step("Test with a wrong token", expected: "The sheet says GitHub does not accept the token.") { context in
            try context.fill([SettingsAccessibilityID.addToken: ReaderPrivateCatalogs.refusedToken])
            try context.testConnection(expecting: SettingsAccessibilityID.addTestFailure)
            try context.reveal(SettingsAccessibilityID.addTestFailure)
          } assertions: { context in
            try context.requireCode("catalog.token_rejected", in: SettingsAccessibilityID.addTestFailure)
            try context.requireEnabled(SettingsAccessibilityID.addConfirm, false, because: "the test failed")
          },
          Step("Close the sheet", expected: "Sources is still empty, and the token is offered to nothing else on the device.") { context in
            try context.tap(SettingsAccessibilityID.addCancel)
            try context.waitFor(SettingsAccessibilityID.sourcesEmpty)
          } assertions: { context in
            try context.requireNoPasswordOffer()
          },
        ]
      ).run(in: self)
    }
  }

  nonisolated final class ReaderMovedCatalogFlows: XCTestCase {
    @MainActor
    func testShouldAskAgainForKeysSavedForAnotherAddress() throws {
      try Flow(
        id: "reader.private.moved-keys", title: "Keys saved for another address are held back until they are entered again", app: ReaderFlows.app,
        tags: ["catalog", "private", "moved"], launch: ReaderFlows.movedCatalogs, devices: [.phone],
        steps: [
          Step("Open the moved catalog", expected: "The page warns that the keys were saved for another address and names the address it has now.") { context in
            try context.open("settings")
            try context.tap(SettingsAccessibilityID.sources)
            try context.openCatalog(named: ReaderPrivateCatalogs.r2Name)
            try context.reveal(SettingsAccessibilityID.sourceElsewhere)
          } assertions: { context in
            try context.requirePresent(SettingsAccessibilityID.sourceRemoveToken, because: "the saved keys can be removed")
            try context.requireAbsent(SettingsAccessibilityID.sourceTokenStatus, because: "nothing is saved for this address")
          },
          Step("Refresh it", expected: "The catalog is not asked, and the one warning says it was not refreshed and why.") { context in
            try context.reveal(SettingsAccessibilityID.sourceRefresh)
            try context.tap(SettingsAccessibilityID.sourceRefresh)
          } assertions: { context in
            try context.requireCode("catalog.credential_for_another_address", in: SettingsAccessibilityID.sourceElsewhere)
            try context.requireAbsent(SettingsAccessibilityID.sourceRefreshFailure, because: "the page already says why where the keys are entered")
          },
          Step("Enter the keys again", expected: "Save Keys is ready. iOS leaves secret fields, and the keyboard under them, out of captures.") { context in
            try context.fill([SettingsAccessibilityID.sourceKeyID: ReaderPrivateCatalogs.keyID, SettingsAccessibilityID.sourceSecret: ReaderPrivateCatalogs.secret])
          } assertions: { context in
            try context.requireEnabled(SettingsAccessibilityID.sourceSaveKeys, true, because: "both keys are typed")
          },
          Step("Save them", expected: "The warning gives way to keys saved on this device.") { context in
            try context.reveal(SettingsAccessibilityID.sourceSaveKeys, maximumScrolls: 40)
            try context.tap(SettingsAccessibilityID.sourceSaveKeys)
            try context.waitFor(SettingsAccessibilityID.sourceTokenStatus)
          } assertions: { context in
            try context.requireAbsent(SettingsAccessibilityID.sourceElsewhere, because: "the keys are saved for this address now")
            try context.requireAbsent(SettingsAccessibilityID.sourceRefreshFailure, because: "the refusal no longer holds")
          },
          Step("Refresh it again", expected: "The catalog answers, so the page counts its novels.") { context in
            try context.reveal(SettingsAccessibilityID.sourceRefresh)
            try context.tap(SettingsAccessibilityID.sourceRefresh)
            try context.waitFor(SettingsAccessibilityID.sourceCount)
          },
          Step("Go back to Sources", expected: "Both catalogs are listed, this one as private.") { context in
            try context.goBack()
            try context.waitFor(SettingsAccessibilityID.sourcesPrivacy)
          } assertions: { context in
            try context.requireNoPasswordOffer()
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldRemoveATokenSavedForAnotherAddress() throws {
      try Flow(
        id: "reader.private.moved-token", title: "A token saved for another address is removed from the catalog’s page", app: ReaderFlows.app,
        tags: ["catalog", "private", "moved"], launch: ReaderFlows.movedCatalogs, devices: [.phone],
        steps: [
          Step("Open the moved catalog", expected: "The page warns that the token was saved for another address.") { context in
            try context.open("settings")
            try context.tap(SettingsAccessibilityID.sources)
            try context.openCatalog(named: ReaderPrivateCatalogs.gitHubName)
            try context.reveal(SettingsAccessibilityID.sourceElsewhere)
          },
          Step("Remove it", expected: "The warning is gone, and the page says GitHub needs a token on this device.") { context in
            try context.reveal(SettingsAccessibilityID.sourceRemoveToken)
            try context.tap(SettingsAccessibilityID.sourceRemoveToken)
            try context.tap(SettingsAccessibilityID.sourceRemoveAccessConfirm)
            try context.waitFor(SettingsAccessibilityID.sourceTokenStatus)
          } assertions: { context in
            try context.requireAbsent(SettingsAccessibilityID.sourceElsewhere, because: "nothing is saved any more")
            try context.requireAbsent(SettingsAccessibilityID.sourceRemoveToken, because: "there is nothing left to remove")
          },
        ]
      ).run(in: self)
    }
  }

  /// Every way a typed secret leaves the screen that the flows above do not take. Each would end in iOS's offer to save it if the field still held it.
  nonisolated final class ReaderSecretFieldFlows: XCTestCase {
    @MainActor
    func testShouldKeepAWebTokenFromPasswords() throws {
      let fields: KeyValuePairs = [SettingsAccessibilityID.addAddress: ReaderPrivateCatalogs.webAddress, SettingsAccessibilityID.addToken: ReaderPrivateCatalogs.webToken]
      try Flow(
        id: "reader.private.secret-web", title: "A web catalog’s token is never offered to Passwords", app: ReaderFlows.app, tags: ["catalog", "private", "secret"],
        launch: ReaderFlows.empty, devices: [.phone],
        steps: [
          Step("Swipe the filled sheet away", expected: "Sources is still empty and nothing covers it.") { context in
            try context.openAddCatalog()
            try context.fill(fields)
            try context.swipeSheetAway()
          } assertions: { context in
            try context.requireNoPasswordOffer()
          },
          Step("Cancel after a refused test", expected: "Sources is still empty and nothing covers it.") { context in
            try context.tap(SettingsAccessibilityID.sourcesAdd)
            try context.fill([SettingsAccessibilityID.addAddress: ReaderPrivateCatalogs.absentAddress, SettingsAccessibilityID.addToken: ReaderPrivateCatalogs.webToken])
            try context.testConnection(expecting: SettingsAccessibilityID.addTestFailure)
            try context.tap(SettingsAccessibilityID.addCancel)
            try context.waitFor(SettingsAccessibilityID.sourcesEmpty)
          } assertions: { context in
            try context.requireNoPasswordOffer()
          },
          Step("Add it, typing the token after a tap on its field", expected: "Sources lists the catalog as private and nothing covers it.") { context in
            try context.tap(SettingsAccessibilityID.sourcesAdd)
            try context.fill([SettingsAccessibilityID.addAddress: ReaderPrivateCatalogs.webAddress])
            try context.fill([SettingsAccessibilityID.addToken: ReaderPrivateCatalogs.webToken])
            try context.testConnection(expecting: SettingsAccessibilityID.addTestResult)
            try context.confirmSheet(SettingsAccessibilityID.addConfirm)
            try context.waitForAbsence(SettingsAccessibilityID.addConfirm)
          } assertions: { context in
            try context.requireNoPasswordOffer()
          },
          Step("Leave its page with a token typed", expected: "Sources shows again and nothing covers it.") { context in
            try context.openCatalog(named: "Sample Catalog")
            try context.fill([SettingsAccessibilityID.sourceToken: ReaderPrivateCatalogs.webToken])
            try context.goBack()
            try context.waitFor(SettingsAccessibilityID.sourcesAdd)
          } assertions: { context in
            try context.requireNoPasswordOffer()
          },
          Step("Save a token on its page", expected: "The page says a token is saved and nothing covers it.") { context in
            try context.openCatalog(named: "Sample Catalog")
            try context.fill([SettingsAccessibilityID.sourceToken: ReaderPrivateCatalogs.webToken])
            try context.reveal(SettingsAccessibilityID.sourceSaveToken, maximumScrolls: 40)
            try context.tap(SettingsAccessibilityID.sourceSaveToken)
          } assertions: { context in
            try context.requireEnabled(SettingsAccessibilityID.sourceSaveToken, false, because: "the typed token was saved and is gone from the page")
            try context.requireNoPasswordOffer()
          },
          Step("Leave its page after saving", expected: "Sources shows again and nothing covers it.") { context in
            try context.goBack()
            try context.waitFor(SettingsAccessibilityID.sourcesAdd)
          } assertions: { context in
            try context.requireNoPasswordOffer()
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldKeepStorageKeysFromPasswords() throws {
      try Flow(
        id: "reader.private.secret-keys", title: "Storage keys are never offered to Passwords", app: ReaderFlows.app, tags: ["catalog", "private", "secret"],
        launch: ReaderFlows.movedCatalogs, devices: [.phone],
        steps: [
          Step("Swipe a filled Cloudflare R2 form away", expected: "Sources shows again and nothing covers it.") { context in
            try context.openAddCatalog()
            try context.chooseCloudflare()
            try context.fillR2(keyID: ReaderPrivateCatalogs.keyID)
            try context.swipeSheetAway()
          } assertions: { context in
            try context.requireNoPasswordOffer()
          },
          Step("Choose another location over typed keys", expected: "The keys are gone from the form and nothing covers it.") { context in
            try context.tap(SettingsAccessibilityID.sourcesAdd)
            try context.chooseLocation(1, option: "s3")
            try context.fill([
              SettingsAccessibilityID.addRegion: "eu-west-1", SettingsAccessibilityID.addBucket: ReaderPrivateCatalogs.bucket,
              SettingsAccessibilityID.addFolder: ReaderPrivateCatalogs.folder, SettingsAccessibilityID.addKeyID: ReaderPrivateCatalogs.keyID,
              SettingsAccessibilityID.addSecret: ReaderPrivateCatalogs.secret,
            ])
            try context.chooseLocation(2, option: "github")
            try context.waitFor(SettingsAccessibilityID.addOwner)
          } assertions: { context in
            try context.requireNoPasswordOffer()
          },
          Step("Cancel it", expected: "Sources shows again and nothing covers it.") { context in
            try context.tap(SettingsAccessibilityID.addCancel)
            try context.waitForAbsence(SettingsAccessibilityID.addCancel)
          } assertions: { context in
            try context.requireNoPasswordOffer()
          },
          Step("Leave a catalog’s page with keys typed", expected: "Sources shows again and nothing covers it.") { context in
            try context.openCatalog(named: ReaderPrivateCatalogs.r2Name)
            try context.fill([SettingsAccessibilityID.sourceKeyID: ReaderPrivateCatalogs.keyID, SettingsAccessibilityID.sourceSecret: ReaderPrivateCatalogs.secret])
            try context.goBack()
            try context.waitFor(SettingsAccessibilityID.sourcesAdd)
          } assertions: { context in
            try context.requireNoPasswordOffer()
          },
        ]
      ).run(in: self)
    }

    @MainActor
    func testShouldKeepAGitHubTokenFromPasswords() throws {
      try Flow(
        id: "reader.private.secret-github", title: "A GitHub token is never offered to Passwords", app: ReaderFlows.app, tags: ["catalog", "private", "secret"],
        launch: ReaderFlows.movedCatalogs, devices: [.phone],
        steps: [
          Step("Swipe the filled form away", expected: "Sources shows again and nothing covers it.") { context in
            try context.openAddCatalog()
            try context.chooseLocation(2, option: "github")
            try context.fillGitHub(token: ReaderPrivateCatalogs.token)
            try context.swipeSheetAway()
          } assertions: { context in
            try context.requireNoPasswordOffer()
          },
          Step("Choose another location over a typed token", expected: "The token is gone from the form and nothing covers it.") { context in
            try context.tap(SettingsAccessibilityID.sourcesAdd)
            try context.chooseLocation(2, option: "github")
            try context.fillGitHub(token: ReaderPrivateCatalogs.token)
            try context.chooseLocation(0, option: "web")
            try context.waitFor(SettingsAccessibilityID.addAddress)
          } assertions: { context in
            try context.requireNoPasswordOffer()
          },
          Step("Leave a catalog’s page with a token typed", expected: "Sources shows again and nothing covers it.") { context in
            try context.tap(SettingsAccessibilityID.addCancel)
            try context.waitForAbsence(SettingsAccessibilityID.addCancel)
            try context.openCatalog(named: ReaderPrivateCatalogs.gitHubName)
            try context.fill([SettingsAccessibilityID.sourceToken: ReaderPrivateCatalogs.token])
            try context.goBack()
            try context.waitFor(SettingsAccessibilityID.sourcesAdd)
          } assertions: { context in
            try context.requireNoPasswordOffer()
          },
          Step("Save a token on its page", expected: "The page says a token is saved and nothing covers it.") { context in
            try context.openCatalog(named: ReaderPrivateCatalogs.gitHubName)
            try context.fill([SettingsAccessibilityID.sourceToken: ReaderPrivateCatalogs.token])
            try context.reveal(SettingsAccessibilityID.sourceSaveToken, maximumScrolls: 40)
            try context.tap(SettingsAccessibilityID.sourceSaveToken)
            try context.waitFor(SettingsAccessibilityID.sourceTokenStatus)
          } assertions: { context in
            try context.requireNoPasswordOffer()
          },
        ]
      ).run(in: self)
    }
  }

  nonisolated final class ReaderStorageFormFlows: XCTestCase {
    @MainActor
    func testShouldShowEveryStorageProvider() throws {
      try Flow(
        id: "reader.private.providers", title: "The storage form asks each provider’s own questions", app: ReaderFlows.app, tags: ["catalog", "private"],
        launch: ReaderFlows.empty, devices: [.phone],
        steps: [
          Step("Amazon S3", expected: "The form asks for the region, bucket, folder and keys.") { context in
            try context.openAddCatalog()
            try context.chooseLocation(1, option: "s3")
            try context.waitFor(SettingsAccessibilityID.addRegion)
          } assertions: { context in
            try context.requireAbsent(SettingsAccessibilityID.addEndpoint, because: "Amazon’s address follows from the region")
          },
          Step("Google Cloud or Firebase", expected: "The form asks for the bucket, folder and keys only.") { context in
            try context.choose(SettingsAccessibilityID.addProviderOption("google"), from: SettingsAccessibilityID.addProvider)
            try context.waitForAbsence(SettingsAccessibilityID.addRegion)
          } assertions: { context in
            try context.requirePresent(SettingsAccessibilityID.addBucket, because: "every provider keeps the catalog in a bucket")
          },
          Step("Another service", expected: "The form asks for the endpoint, region, bucket, addressing, folder and keys.") { context in
            try context.choose(SettingsAccessibilityID.addProviderOption("other"), from: SettingsAccessibilityID.addProvider)
            try context.waitFor(SettingsAccessibilityID.addEndpoint)
          } assertions: { context in
            try context.requirePresent(SettingsAccessibilityID.addAddressing, because: "another service may need either addressing style")
          },
          Step("An R2 jurisdiction", expected: "Cloudflare R2 shows the European Union as the bucket’s jurisdiction.") { context in
            try context.choose(SettingsAccessibilityID.addProviderOption("cloudflare"), from: SettingsAccessibilityID.addProvider)
            try context.choose(SettingsAccessibilityID.addJurisdictionOption("eu"), from: SettingsAccessibilityID.addJurisdiction)
            try context.waitForAbsence(SettingsAccessibilityID.addJurisdictionOption("eu"))
          } assertions: { context in
            try context.requirePresent(SettingsAccessibilityID.addAccount, because: "the form is still Cloudflare’s")
          },
        ]
      ).run(in: self)
    }
  }
#endif
