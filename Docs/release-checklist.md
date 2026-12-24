# Release checklist: Novel Forge, Shadow Accrue, Shadow Reader and Shadow Folio

What a store release needs from the owner, in the order it is done. The code builds and tests without any of it; every item here is a decision,
an account step or a check on real devices that no agent can make. Tick each item and note the answer given, so the next release can reuse it.
Sections 1 to 4 were written for Novel Forge and Shadow Accrue; section 5 adds what Shadow Reader needs on top of them, and section 6 what Shadow Folio does.

| Run | Value |
| --- | ----- |
| Date | |
| Commit | |
| Marketing version and build number | |
| Signed by (team id) | |

## 1. Build variables, archive and export

Store-build options are environment variables read when the workspace is generated (see Store builds in the README). One generation serves both
apps, and a variable left out on the next generation goes back to its development default, so set them all every time.

| Variable | Store value | Notes |
| -------- | ----------- | ----- |
| `TUIST_DEVELOPMENT_TEAM` | the team id | Without it the iCloud, push and keychain-sharing capabilities are not emitted |
| `TUIST_MARKETING_VERSION` | e.g. `1.0.0` | The version App Store Connect shows |
| `TUIST_BUILD_NUMBER` | one higher than the last upload of that version | App Store Connect refuses a build number it has seen |
| `TUIST_USES_NON_EXEMPT_ENCRYPTION` | `true` or `false`, from section 3 | Unset, every upload stops to ask the export-compliance question |
| `TUIST_UNRESTRICTED` | unset | Set to `1` only for a Novel Forge build App Review has accepted with unrestricted writing (section 3) |
| `TUIST_FOLIO_ONE_DRIVE_CLIENT_ID`, `TUIST_FOLIO_GOOGLE_DRIVE_CLIENT_ID` | the client ids of [`folio-setup.md`](folio-setup.md) | Unset, Shadow Folio shows that drive as not available in this build |
| `TUIST_ACCRUE_BANK_MESSAGES` | unset | Set to `1` only for the internal bank message pilot of Shadow Accrue (README) |

- [ ] Generate and check the options:

  ```sh
  export TUIST_DEVELOPMENT_TEAM=ABCDE12345 TUIST_MARKETING_VERSION=1.0.0 TUIST_BUILD_NUMBER=1 TUIST_USES_NON_EXEMPT_ENCRYPTION=false
  mise run bootstrap
  mise run check:build-options
  mise run lint
  ```

- [ ] For iPhone and iPad, `mise run release:ios -- --app <App> --version 1.0.0 --encryption <true|false> [--upload]` (team `FT4G63DT7K` unless `--team`) does the
  generation, archive, export and checks below in one step (see `--help`); the Mac is archived by hand.
- [ ] Archive each app for each platform it ships on. In Xcode: pick the scheme, the destination "Any iOS Device" or "Any Mac", then Product >
  Archive, and Organizer's Distribute App > App Store Connect. From the command line, with the team's account signed in to Xcode (signing is
  automatic):

  ```sh
  xcodebuild archive -workspace ShadowLibrary.xcworkspace -scheme NovelForge -configuration Release \
    -destination 'generic/platform=iOS' -archivePath ~/Archives/NovelForge-iOS.xcarchive -allowProvisioningUpdates
  xcodebuild archive -workspace ShadowLibrary.xcworkspace -scheme NovelForge -configuration Release \
    -destination 'generic/platform=macOS' -archivePath ~/Archives/NovelForge-macOS.xcarchive -allowProvisioningUpdates
  xcodebuild -exportArchive -archivePath ~/Archives/NovelForge-iOS.xcarchive -exportOptionsPlist ExportOptions.plist \
    -exportPath ~/Archives/NovelForge-iOS -allowProvisioningUpdates
  ```

  Repeat with `-scheme Accrue`. `ExportOptions.plist` (kept outside the repository) sets `method` to `app-store-connect`, `destination` to
  `upload` (or `export` to upload by hand) and `teamID`.
- [ ] Check the push entitlement of an exported build. Every configuration carries `aps-environment` `development`, so development-signed Release
  builds work; export re-signs with the distribution profile, which must turn it into `production`:
  `codesign -d --entitlements - <exported app>` shows `aps-environment` (`com.apple.developer.aps-environment` on the Mac) as `production`.
- [ ] The build number goes up by one for every upload, and the workspace is generated again before each archive.

## 2. Apple Developer and App Store Connect

- [ ] App IDs: `com.shadow.apps.novelforge` and `com.shadow.apps.accrue`, one App ID each for iPhone, iPad and Mac (one target builds all three,
  so one App Store Connect record per app carries both the iOS and the macOS platform). Automatic signing registers the App IDs; check that each
  has iCloud with CloudKit and Push Notifications.
- [ ] iCloud containers `iCloud.com.shadow.apps.novelforge` and `iCloud.com.shadow.apps.accrue`, assigned to their App IDs. The keychain group
  `<team id>.com.shadow.apps.shared` needs no registration.
- [ ] CloudKit schema, by hand, before any store build syncs. No build ever writes to the Development environment of the `iCloud.com.…`
  containers (Debug runs in `iCloud.dev.…`, store builds in Production, which creates nothing), so in CloudKit Console open each container's
  Development environment, add the record type `VaultObject` with `path` (String), `size` (Int(64)), `bytes` (Bytes) and `parts` (Asset, List),
  save, deploy the schema to Production and check that Production lists it. Without it every save is refused as CloudKit error 12 (Invalid
  Arguments) and sync reports "iCloud refused the request." The layout is frozen once deployed (`CloudKitRecordLayout`).
- [ ] App Store Connect records: one per app, with the bundle id above, the name, the primary language, the SKU and both platforms.
- [ ] Display names. Set: "Novel Forge" and "Shadow Accrue", from `Project.app(displayName:)` in each app's `Project.swift`, written as `CFBundleDisplayName` (home screen) and `CFBundleName` (the Mac's menu bar) and checked by
  `mise run check:build-options`. Check that the App Store Connect names match. The Mac's bundle file stays `NovelForge.app` or `Accrue.app`.
- [ ] TestFlight groups per app: an internal group for the team (no review), and an external group whose first build goes through Beta App Review.
  Both apps reach Mac testers through TestFlight for Mac.

## 3. Decisions and checks only the owner can make

### App Privacy labels

Both privacy manifests declare no tracking, no tracking domains and no collected data types; the reasons for their required-reason APIs are in
[`privacy-manifests.md`](privacy-manifests.md). The labels in App Store Connect are the owner's answer and must agree with the manifests and with
what the apps do:

- Neither app has an account, analytics, advertising, crash reporting or a server of the developer's. Nothing reaches the developer.
- AI requests go from the owner's device to the provider the owner chose (Anthropic or OpenRouter), under the owner's own key and only for the
  kinds of data the owner allowed in AI settings; OpenRouter passes a request on to the company that runs the chosen model. In Shadow Accrue that is
  the text of a receipt, and expenses, budgets, subscriptions and savings goals, under two consents. Whether a provider the owner signs up with themselves counts as the
  developer's third-party partner is the question the labels turn on.
- Sync goes, encrypted on the device, to the storage the owner chose (their iCloud private database, an S3 bucket or a local folder).
- Share Diagnostics hands a zip to the share sheet only when the owner taps it; it holds counts, flags, codes and scrubbed log lines, never content
  or keys. If the owner asks people to send it to a support address, decide whether that is collection.

- [ ] Labels answered for Novel Forge.
- [ ] Labels answered for Shadow Accrue.

### Age rating

- [ ] Novel Forge, standard build: the writing comes from the owner's own model provider through standard routes, which the hard line does not
  screen. Answer the questionnaire for AI-generated fiction the author steers.
- [ ] Novel Forge, unrestricted build (only if one ships): the plan asks for the highest rating, the declared-age gate (`AdultConfirmationModel`,
  off by default), a published contact address and the hard line as the filtering method.
- [ ] Shadow Accrue: it records spending, budgets and savings the owner types in, moves no money and connects to no bank. Its answers come from the
  owner's own model provider and are not financial advice; answer the questionnaire's AI questions accordingly.

### Export compliance

- [ ] Classify the encryption. Both apps encrypt sync data end to end on the device with CryptoKit (ChaChaPoly, HPKE, Curve25519, HKDF, HMAC) in
  `ShadowSync`, besides HTTPS through the system. The answer becomes `TUIST_USES_NON_EXEMPT_ENCRYPTION` (`true` or `false`), written into each
  build as `ITSAppUsesNonExemptEncryption`; any documentation it requires goes to App Store Connect.

### Pages, contact, icons and categories

- [ ] A privacy policy URL and a support URL for each app (App Store Connect requires the privacy policy) and a
  contact address. Set them in App Store Connect and in each app's `AppIdentity` (`privacyPolicyURL`, `supportURL`, `contactAddress` in
  `NovelForgeIdentity.swift` and `AccrueIdentity.swift`); About shows a row only for a value that is set. The policy must agree with the About
  screen's "What leaves this device" and with the App Privacy labels.
- [ ] Shadow Accrue's icon, rising stacks of coins, awaits approval.
- [x] The other icons, approved 2026-12-07: `mise run icons` draws every app's set from `Scripts/generate-app-icons.swift` on one indigo (Novel Forge a
  quill with an ember, Reader a shelf of books, Catalog design tiles). The iOS light icon is opaque; the dark and
  tinted ones and the Mac sizes have transparency.
- [ ] Icons on hardware: each app's icon on an iPhone home screen in light, dark and tinted, and in the Mac's Dock and Finder.
- [ ] Categories: the App Store primary and secondary category in App Store Connect, and the Mac's `LSApplicationCategoryType` through
  `Project.app(category:)` (now Novel Forge Productivity, provisional, and Shadow Accrue Finance).
- [ ] Purpose strings: the camera wording of both apps in their `Project.swift` is a draft.

### Notes for App Review

App Review has no key for a model provider, so both apps carry a demo: sample content with answers scripted on the device, no key, nothing sent
anywhere, and the owner's own data untouched. Draft for the review notes, to adjust before sending:

> **Novel Forge.** On first launch the library is empty and shows a welcome. Tap **Try the Demo**. (It is also offered in AI settings and in the
> sheet that opens when an AI action finds no provider, as "Try without a key".) A "Demo" badge appears at the top. Open the sample novel
> *The Salt Clock*, then in Chat ask, for example, "What should happen next?" or "Tell me about the cast"; use Plan next chapter, generate
> chapter 1, approve and finalize it. The first request asks permission to use the novel's text; in the demo that permission says nothing is
> sent. Answers come from a script on the device: no account or key is needed and nothing leaves the device. **Leave Demo** at the top deletes
> everything made in the demo and returns to the empty library.
>
> **Shadow Accrue.** On first launch it shows a welcome. Tap **Try the Demo** there; nothing needs to be set up
> first. (Settings and Ask offer it too once set up, and on the Mac the Settings window's AI tab at any time.) A "Demo" badge appears at the top.
> The demo opens five months of money (Home's limit with closed months and savings, a foreign trip, a partial refund and a goal); Ask and receipt
> reading answer from a script on the device, and reminders, sync and closing budget periods are off in it. Nothing is sent anywhere. **Leave Demo** deletes the demo's data and returns to setup, since no data
> of your own was made.

The `-ShadowDemo` launch argument enters the demo too, but only for UI tests and local runs; App Review launches the app from the home screen.

- [ ] Notes approved and entered for Novel Forge.
- [ ] Notes approved and entered for Shadow Accrue.

### Reviews and device checks still open

- [ ] Phase 0 beta review: a TestFlight build sent to Beta App Review that describes unrestricted writing and entering one's own provider key.
  Record the result here. Until App Review accepts a build containing unrestricted writing, store builds leave `TUIST_UNRESTRICTED` unset.
- [ ] Before any build with `TUIST_UNRESTRICTED=1`: CI never compiles with `SHADOW_UNRESTRICTED`, so run
  `swift test --package-path Packages/NovelForgeKit -Xswiftc -DSHADOW_UNRESTRICTED` and, generated with the variable,
  `tuist test NovelForge --platform macOS --no-selective-testing`.
- [ ] OpenRouter sign-in on a device: Sign in with OpenRouter in AI settings must come back to the app through the custom-scheme callback
  (`com.shadow.apps.<app>://openrouter-sign-in`), which OpenRouter has not been confirmed to accept. If it does not, hide the button; the fallback
  is a flow in which the owner pastes the returned code, which is not built. Pasting an OpenRouter key works either way.
- [ ] Consent wording. The disclosures under-name what is sent and await the owner's approval of new wording: Novel Forge's novel-text disclosure
  leaves out parts of the context it sends (story settings, style instructions, plans, canon state, summaries and drafts, check findings);
  no disclosure mentions scheduled nightly runs or OpenRouter passing requests on. New wording raises the
  disclosure versions, so owners are asked again.
- [ ] [`hardware-checklist-phase8.md`](hardware-checklist-phase8.md): continued processing, the Mac worker and hand-off on real devices.
- [ ] [`hardware-checklist-accrue.md`](hardware-checklist-accrue.md): onboarding with sync, the money screens, reminders, receipts, Ask, export,
  restore and deletion.

## 4. Known follow-ups that matter for a release

None blocks a TestFlight build; each changes what a reviewer or a first owner may meet.

- The About screen's keychain line (`AboutDisclosure.keychain`) names "storage credentials" among what iCloud Keychain keeps, which is true while an app
  offers S3 as its only storage with credentials. A OneDrive or Google Drive sign-in stays on the device, so an app that gets a client id for either
  (`CloudClients` in the project helpers) shows `AboutDisclosure.syncKeychain` and `.storageAccounts` in the same change.
- QA-141, open: XCUITest has waited about 60 s for Novel Forge to go idle after a chat send, once in 10 to 20 rounds. Examined: the audit's process
  samples taken during a stall (main thread parked in its run loop, no CPU on any thread, so not an app hang), and a source search for repeating
  animations and timers. Ruled out as a lasting animation in Novel Forge's screens: the design system's skeleton, indeterminate linear progress and
  one-time-code caret (Novel Forge's one linear progress has a value, and it shows none of the others), and the `TimelineView` button spinner (macOS
  only). Not ruled out: system animations (keyboard, text caret, glass), the busy `ProgressView`s and the live turn's one-second `TimelineView` if
  one outlives its work. The cause is unknown and nothing was changed in the app; `NovelForgePerformanceTests` attaches the view hierarchy and a
  screenshot to any tap over 20 s.
- The Novel Forge app tests cover an isolated draft's summary only while unrestricted writing is unavailable (`AmendSummarizeTests`); add the
  counterpart under `.enabled(if: UnrestrictedWriting.isAvailable)` before an unrestricted build.
- The known follow-ups of [`hardware-checklist-phase8.md`](hardware-checklist-phase8.md) and
  [`hardware-checklist-accrue.md`](hardware-checklist-accrue.md), of which this touches a first owner most: a job run iOS gave no background time keeps its lease up to 6 minutes after the app is
  suspended.

## 5. Shadow Reader

Shadow Reader (`Apps/Reader`, scheme `Reader`) goes through sections 1 and 2 like the other apps; what differs is below. It has no AI, no demo
and no Health, and none of its screens has been run by automation yet, so its hardware checklist is the first real run of every screen.

### Build and records

- [ ] Archive with `-scheme Reader` for `generic/platform=iOS` and `generic/platform=macOS`, as in section 1.
- [ ] App ID `com.shadow.apps.reader` with iCloud (CloudKit) and Push Notifications; iCloud container `iCloud.com.shadow.apps.reader`; the
  `VaultObject` record type deployed to Production in its container too (section 2's CloudKit schema step, once per container).
- [ ] App Store Connect record "Shadow Reader" (`Project.app(displayName:)` in `Apps/Reader/Project.swift`), both platforms, primary category
  Books (`public.app-category.books` is already the Mac's `LSApplicationCategoryType`).
- [x] Icon: the shelf of books from `mise run icons`, approved 2026-12-07 (on hardware: section 1's icon check).
- [ ] `.shadownovel` files: Reader declares `com.shadow.apps.novelforge.novel` as an imported type and Novel Forge exports it. Check on a device with
  only Reader installed and on one with both that a `.shadownovel` file shows Reader's icon and "Open with Shadow Reader" (hardware checklist §2).

### Decisions only the owner can make

- [ ] App Privacy labels. Reader has no account, analytics, advertising or server of the developer's. It sends requests only to the catalogs the
  owner adds, or to GitHub's API for one kept in a GitHub repository (static files, a generic user agent and language, no device details, the owner's
  token or an S3 signature for a private catalog); a catalog sees which of its novels and chapters are fetched, whose token or key was used and the
  device's network address. Sync goes, encrypted on the device, to the owner's storage, and only the
  library's state (works, progress, statuses, shelves, bookmarks, sources without tokens or keys, settings), never downloaded text. Decide whether a
  catalog counts as a third party under the labels; Share Diagnostics is as in section 3.
- [ ] Age rating. Reader ships no content: it shows text and images from `.shadownovel` files and catalogs the owner chooses. Answer the questionnaire's
  user-generated and unrestricted-content questions with that in mind, and decide whether a curated default catalog should ever ship.
- [ ] Export compliance: the same end-to-end sync encryption as the other apps (`ShadowSync`), plus HTTPS through the system.
- [ ] Privacy policy and support URLs and a contact address in App Store Connect and in `AppIdentity.reader` (`ReaderIdentity.swift`); About shows
  a row only once one is set. The policy must agree with `AboutDisclosure.reader` ("What leaves this device").
- [ ] Update settings sync with the library (daily check, Wi-Fi only, notify, download automatically and its limit live in `rd_settings`). Decide
  whether they should be per device before the first release, since moving them later changes what an owner's devices already agreed on.

### Notes for App Review

Reader has no demo and ships no novels, so App Review needs something to read. Host a sample catalog over HTTPS (publish one with
`mise run catalog:publish`, or upload `Packages/ReaderKit/Fixtures/catalog/site-v1/` as is, to GitHub Pages or any static host; plain `http` is
refused except on the device itself), check it with `mise run catalog:check`, and give its address in the notes. Draft:

> **Shadow Reader.** On first launch choose where the library lives (iCloud or This Device Only). Open **Browse**, tap **Add Catalog**, enter
> `<catalog address>` and add it (no token is needed). Open a novel, tap **Read Chapter 1** or **Download to This Device**, and read;
> the reading screen's controls show on a tap in the middle of the page. The app also opens `.shadownovel` files exported by Novel Forge (**Import a
> Novel** in the empty library, Import Novel… in the Mac's File menu, or Open With).
> Shadow Reader has no account and sends nothing to the developer; it asks only the catalogs you add for their files.

- [ ] Sample catalog hosted, its address checked from a device, and the notes approved and entered.

### Device checks and known follow-ups

- [ ] [`hardware-checklist-reader.md`](hardware-checklist-reader.md): every screen on iPhone, iPad and Mac, VoiceOver and Dynamic Type, file
  opening, catalogs with a token, downloads and updates, notifications, sync of progress and bookmarks between two devices, removal and Storage.
- [ ] Its known limitations, of which these reach a first owner: catalog downloads run in the foreground only (no background `URLSession`), so a
  long download on iPhone pauses when the app leaves the screen; the chapter list cannot tell a new chapter from a revised one (one "Updated" tag)
  until a schema version records when a chapter first appeared; "Notify About New Chapters" reads as on from the first launch but notification
  permission is asked only when the owner turns it on, so a new library is silent until then.
- [ ] Catalog's token goldens: the Reader tokens added to `Design/tokens.json` change `Apps/Catalog/Goldens/macos/Tokens-light.png` and
  `Tokens-dark.png`; run `mise run screenshots -- --golden check`, review, then `--golden accept` and commit them.

## 6. Shadow Folio

Shadow Folio (`Apps/Folio`, scheme `Folio`) goes through sections 1 and 2 like the other apps; what differs is below. It has no AI, no demo and no Health. It was
written without a Mac, so nothing here counts before section 1 of its hardware checklist has passed.

### Build and records

- [ ] Sections 1 and 2 of [`hardware-checklist-folio.md`](hardware-checklist-folio.md) passed: the first Xcode build, all tests, and writing on real devices.
- [ ] Archive with `-scheme Folio` for `generic/platform=iOS` and `generic/platform=macOS`, as in section 1, with both drive client ids set.
- [ ] App ID `com.shadow.apps.folio` with iCloud (CloudKit) and Push Notifications; iCloud container `iCloud.com.shadow.apps.folio`; the `VaultObject`
  record type deployed to Production in its container too (section 2's CloudKit schema step, once per container).
- [ ] App Store Connect record "Shadow Folio", both platforms, primary category Productivity.
- [ ] Icon: `mise run icons` run on a Mac, its result looked at and approved. The committed files were drawn by a stand-in.
- [ ] File types: `.foliobackup` and `.foliopages` show Folio's icon and open in it (hardware checklist 6.4).

### Storage providers

- [ ] Microsoft: the app registration of [`folio-setup.md`](folio-setup.md) section 3, with a publisher name, privacy and terms addresses, since a personal account shows
  them at sign-in. An unverified publisher is named as such to work and school accounts.
- [ ] Google: the consent screen published to production. Google lists `drive.appdata` as
  [non-sensitive](https://developers.google.com/workspace/drive/api/guides/api-specific-auth), which needs only its basic app verification.
- [ ] Section 5 of the hardware checklist done with the release registrations, not the development ones.

### Decisions only the owner can make

- [ ] App Privacy labels. Folio has no account, analytics, advertising or server of the developer's. What it sends goes, encrypted on the device, to the storage the
  owner chose; Microsoft or Google also learn that the app was signed in to, as with any sign-in.
- [ ] Age rating. Folio ships no content beyond its templates and start pages; what is in it is the owner's.
- [ ] Export compliance: the same end-to-end sync encryption as the other apps (`ShadowSync`), plus HTTPS through the system.
- [ ] Privacy policy and support URLs and a contact address in App Store Connect and in `AppIdentity.folio` (`FolioIdentity.swift`); About shows a row only once
  one is set. The policy must agree with what About says leaves the device.

### Notes for App Review

> **Shadow Folio.** On first launch choose where your workspace is kept; **This Device Only** needs no account. The start pages show what the app does. Type `/` in a
> page for every kind of block, open **Templates** for ready-made pages and databases, and use **Import…** and **Export…** in the menu for files.
> Shadow Folio has no account of its own and sends nothing to the developer.
