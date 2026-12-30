# Hardware checklist: Shadow Reader on iPhone, iPad and Mac

Checks that need a signed build on real devices. The UI-test flows in `Apps/Reader/UITests` (`reader.smoke.*`, `reader.library.*`, `reader.tour.*`,
`reader.catalog.download`, `reader.updates.apply`, `reader.private.*`) run on the iPhone simulator against catalogs answered inside the app, with
made-up tokens and keys; they reach no real host, keychain or iCloud, so they replace no row below. The app's tests (`tuist test Reader`) cover its
models with fakes and `ReaderKit` covers the core. "Needs two devices" rows cannot be done by one device.

Run the sections in order; each one leaves the devices ready for the next. Write the result of each check in its last column (pass, fail, or what
happened instead), and note anything unexpected below the table.

Timings and limits to keep in mind: a place is recorded once the reader has stayed 4 seconds in a chapter, at most once every 5 seconds; another
device's place is offered when it is more than one chapter ahead; the daily update check runs when a window becomes active, at most once a day, and
a catalog that could not be reached is tried again after an hour, doubling up to a day; automatic downloads (off by default) take only updates of
novels being read, up to 5 MiB; a library keeps chapters of at most 2 MiB and one download of at most 128 MiB on iPhone and iPad (256 MiB on the
Mac); the reading screen keeps at most 8 chapters laid out at once; a removed download's files are freed a minute after they were written at the
earliest.

The Mac keeps the library under `~/Library/Containers/com.shadow.apps.reader/Data/Library/Application Support/com.shadow.apps.reader/Vaults/`:
`Default/` (main store), `Default-content/` (downloads, catalog mirror, update ledger, search index) and `Default-Work/Downloads/` (downloads in
flight).

| Run | Value |
| --- | ----- |
| Date | |
| Commit | |
| iPhone (model and iOS version) | |
| iPad (model and iPadOS version) | |
| Mac (model and macOS version) | |
| Catalogs used (public and private addresses) | |

## Record of runs

Add a row for every run, so a release can tell what was last checked on devices. No run has been recorded yet.

| Date | Commit | Sections run | Failed or skipped rows |
| ---- | ------ | ------------ | ---------------------- |
| | | | |

## 1. Signed build

Needs an Apple Developer team with iCloud for `com.shadow.apps.reader` and the container `iCloud.com.shadow.apps.reader`, an iPhone, an iPad (or a
second iPhone) on the same Apple Account, a Mac, two catalogs over HTTPS (one public; one private behind a Bearer token, see
`catalog-hosting.md`), a `.shadownovel` exported by Novel Forge, a large one (a few hundred chapters, one chapter near 2 MiB), and a `.novelforge` archive.

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 1.1 | Export `TUIST_DEVELOPMENT_TEAM`, run `mise run bootstrap`, build and install Reader on the iPhone, the iPad and the Mac. | Builds sign and install with no manual entitlement or Info.plist edits. | |
| 1.2 | Inspect the iPhone app's `Info.plist` (`plutil -p` on the built `.app`). | `UIBackgroundModes` holds only `remote-notification`; `UTImportedTypeDeclarations` declares `com.shadow.apps.novelforge.novel` (extension `novel`); `CFBundleDocumentTypes` lists it as Viewer; `LSSupportsOpeningDocumentsInPlace` is true; `ShadowCapabilities` lists `CloudKitContainer`, `PushNotifications` and `SharedKeychainGroup`; `CFBundleDisplayName` is "Shadow Reader". | |
| 1.3 | Inspect the Mac app's entitlements (`codesign -d --entitlements - Reader.app`) and `PrivacyInfo.xcprivacy` in its resources. | App sandbox on, outgoing network connections and user-selected read-write files allowed; the privacy manifest declares UserDefaults CA92.1, FileTimestamp 3B52.1 and DiskSpace E174.1, no tracking and no collected data. | |

## 2. First run and opening files

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 2.1 | Launch Reader on the iPhone for the first time. | The welcome says what Shadow Reader does; after Get Started it asks where the library lives: iCloud (offered only when signed in to iCloud) or This Device Only. Choose This Device Only. | |
| 2.2 | Relaunch. | The welcome does not come back; the empty library offers Import a Novel and Browse. | |
| 2.3 | In Files, tap the `.shadownovel` file while Reader is not running (cold start). | Reader opens and shows the import review once the library has opened: title, author, chapter count, size, Add. Add imports it and the novel opens in the library. | |
| 2.4 | On the Mac, quit Reader, then double-click the `.shadownovel` in Finder; then use Open With › Shadow Reader with Reader running; then File › Import Novel… (⌘O). | Each opens the import review in a window; a cold start loses no file; with two windows open, the review shows in one window only. | |
| 2.5 | Open the same `.shadownovel` again, then a re-export of it with one chapter revised and one added. | The review says Update, not Add, with counts of new, revised and unchanged chapters and the bytes to store; nothing is duplicated, and the reading place and bookmarks stay. | |
| 2.6 | Open a `.novelforge` archive, a renamed `.zip` that is not a reading copy, and a truncated `.shadownovel`. | Each is refused with a message that names the reason (a project archive is explained as such), and nothing is written. | |
| 2.7 | Open a reading copy exported by an older Novel Forge (no chapter ids). | It imports, and the review warns that chapters are matched by number. | |
| 2.8 | Import the large `.shadownovel` on the iPhone. | The import finishes without the app being killed; the review and progress stay responsive. | |

## 3. Library, novel page and covers

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 3.1 | Import three novels: one with a supplied cover, two without (different first tags). | The supplied cover shows as is; the other two get generated covers (Frame, Band or Plate layouts, an ornament from the first tag, a paper and ink pair from the palette), legible titles of any length, the same cover on every launch and device. | |
| 3.2 | Look at the generated covers in light and dark, at the grid's sizes, and in the novel page's blurred header. | Titles never overflow or clip; contrast reads well in both appearances. | |
| 3.3 | Open a novel's page: Continue, Chapters, Details, Gallery, Notes; set a status, a rating and a shelf; sort and filter the library. | Each change shows at once and survives a relaunch; the “Last read” label on the library follows the last novel read, tapping a cover opens it where it was left, and its ⋯ button opens the novel's options. | |
| 3.4 | Remove a novel from the library, then undo by importing it again. | The confirmation says what happens on this and other devices; the novel comes back with its place, bookmarks and shelves. | |

## 4. Reading

Run on the iPhone, then repeat 4.1 to 4.6 on the iPad (portrait and landscape) and the Mac (resize the window).

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 4.1 | Open a chapter in Continuous mode and scroll through two chapters. | Text renders with the chosen font, size and spacing; chapters follow one another; no blank or duplicated lines at chapter joins. | |
| 4.2 | Switch to Paged, then Chapter mode (Appearance sheet, or Reading › Mode on the Mac). | Pages fill the screen with no cut lines; the place is kept across mode changes; rotation and window resizes repaginate and keep the paragraph in view. | |
| 4.2a | In Chapter mode on the iPhone and iPad, pull past the end and the start of a chapter: slightly, then about a third of the screen. Repeat on its side. | “Pull for the next chapter” stands in its own space after the text. A slight pull springs back; a long one says Release and taps once, and letting go opens the next chapter at its start or the previous one at its end. Scrolling fast into an edge never leaves the chapter. | |
| 4.2b | On the Mac, press → and ← in Continuous and Chapter modes, then in Paged mode; press Space and Shift-Space. | In the scrolling modes → opens the next chapter and ← the previous one, each at its start; holding a key moves one chapter only. In Paged mode they turn pages. Space scrolls by a screen. | |
| 4.3 | In Paged mode, tap the left, middle and right thirds; set tap zones to Swapped, then Off. In Continuous and Chapter modes, tap the top, middle and bottom. | Paged, Standard: right goes forward, left back, middle toggles the controls; Swapped reverses the sides; Off makes every tap toggle the controls. A first-use hint shows once, in Paged mode only. Continuous and Chapter: a tap only toggles the controls and never scrolls, and Appearance offers no tap zones. | |
| 4.4 | Open an RTL novel (language `ar` or `he`, or `direction` `rtl`) and a Japanese or Chinese one. | RTL paragraphs align and flow right to left and the tap zones mirror; CJK text wraps correctly with the system fonts. | |
| 4.5 | Appearance sheet: every theme (App, Light, Dark, Paper, Black), every font, text size, line height, margins, paragraph spacing, first-line indent, justification, hyphenation, Dim the page. | Each applies at once without losing the place; Paper and Black keep their surfaces whatever the system appearance; Dim darkens the page only. | |
| 4.6 | Open Contents and Bookmarks; add a bookmark with a note, jump to it, remove it. | Contents marks read, current and updated chapters; jumping lands on the bookmarked paragraph. | |
| 4.7 | Open a chapter with a scene image, a remote image and links (`https`, `mailto`, `javascript:`). | The scene image shows and zooms; the remote image shows "Image not included"; `https` and `mailto` ask "Open this link?" first; `javascript:` does nothing. | |
| 4.8 | Open a novel from a search hit or a bookmark, then close it without touching the page. Reopen from the library. | The place is not moved by merely opening: Continue still points where reading last stopped. Then read a few pages, wait 5 seconds, close and reopen: the place is restored to the paragraph. | |
| 4.9 | Read to the end of the last chapter of a completed novel. | The finish prompt shows once; the status becomes Finished when chosen. | |
| 4.10 | Put the app in the background in the middle of a chapter, kill it from the app switcher, relaunch. | The place recorded before backgrounding is restored. | |
| 4.11 | Read the 2 MiB chapter in every mode, watching memory in Xcode's gauge or Instruments; jump around Contents quickly. | No hang over a second, no memory warning or kill; memory falls back after leaving the chapter. | |

## 5. Accessibility and appearance

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 5.1 | VoiceOver on every screen: welcome, library, novel page, import review, reader (controls and text), Contents, Bookmarks, Appearance, Updates, update sheet, Browse, catalog novel, Search, Settings, Sources, Add Catalog, Update settings, Storage. | Every control has a meaningful label; images in chapters read their alt text; covers read the title; the reader's text can be read continuously and by paragraph. | |
| 5.2 | Dynamic Type at the largest accessibility size (AX5) on the iPhone, every screen above. | Nothing is cut or overlaps; rows grow; the reader's own text size is separate from Dynamic Type and still adjustable. | |
| 5.3 | Reduce Motion on. | Transitions are calm; a search hit's highlight stays longer (4 s rather than 2.5 s). | |
| 5.4 | Reduce Transparency and Increase Contrast on. | Glass chrome (bars, tab bar, sheets, reader controls) turns opaque and stays legible; the reader's palettes switch to their increased-contrast values. | |
| 5.5 | Light and dark; the app theme in Settings (System, Light, Dark). | The app follows the chosen theme; content surfaces are flat, glass only on the navigation layer. | |
| 5.6 | Set the device to Arabic or Hebrew. | The interface mirrors; the reading screen keeps each novel's own direction. | |
| 5.7 | iPad in portrait, landscape, Split View and Stage Manager; Mac window from minimum size to full screen. | Compact width shows the tab bar (Library, Browse, Search, Settings; Updates from Library's bell); regular width shows three columns with a sidebar of all five; switching keeps the selection. | |
| 5.8 | Mac menus: ⌘N, ⌘O, ⌘, , ⌘1 to ⌘5, Reading › Contents (⌥⌘C), Bookmarks (⌥⌘B), Appearance, Mode, Previous and Next Chapter (⌥⌘← ⌥⌘→). | ⌘N opens a new window; the Go items select their section; the Reading items act on the focused window's open reader and are disabled with none, while it loads or under a sheet. | |

## 6. Catalogs

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 6.1 | Browse › Add Catalog with the public catalog's address. | The catalog is checked before it is added, then its novels list with covers, the latest update first; search, the genre, status and length filters, and the tags in the Genre sheet work. | |
| 6.2 | Turn on Airplane Mode and browse. | The catalog's last copy still lists and searches. | |
| 6.3 | Add the private catalog without a token, then with a wrong one, then the right one. | The first two are refused as needing access; the right one adds. | |
| 6.4 | On the second device (after section 8 has turned sync on), open the private catalog. | The source is there but asks for its token again: tokens stay in each device's keychain. | |
| 6.5 | Add an `http://` address on a public host, and a catalog whose `index.json` redirects to another host. | The first is refused as insecure; the second fails without contacting the other host (check the server log). | |
| 6.6 | Refresh a catalog that has not changed (watch the server log). | The index and updates feed answer `304`; nothing else is fetched. | |
| 6.7 | Report a novel from a catalog whose `contact` is an email address, then one whose contact is plain text. | The first opens a mail draft; the second shows the text and opens nothing. | |
| 6.8 | Add Catalog › S3 Storage with a private bucket and a read-only key (`catalog-hosting.md`): first with a bucket name in capitals, then a wrong secret, then the right one. On the Mac too. | The first is named on the Bucket field, which takes the focus; the second is refused as a wrong secret; the third adds. Passwords never offers to save the keys. | |
| 6.9 | In the same form, type keys, then change the provider, then go to Web Address and back. | The keys are empty after each change; Add is off until a new test passes. | |
| 6.10 | On the second device, open the S3 catalog under Settings › Sources. | It says no keys are saved here and asks only for the two keys; after saving them, Refresh works. | |
| 6.11 | The S3 and GitHub forms and a catalog's page with VoiceOver and at the largest Dynamic Type size. | Every field and menu is named, a wrong field's message is read after it, the segmented choices become menus, nothing is cut. | |
| 6.12 | Add Catalog › GitHub with a private repository and a fine-grained, read-only token (`catalog-hosting.md`): paste the folder's address under Repository, then test with a wrong token, then the right one. On the Mac too. | The fields fill in when the field is left; the wrong token is refused as one GitHub doesn't accept; the right one adds. Passwords never offers to save it. | |
| 6.13 | Refresh the GitHub catalog twice, download a novel, and stop and resume a download of a large one. | The second refresh is quick; the novel opens; the stopped download goes on rather than starting over. | |
| 6.14 | On the second device, refresh the GitHub catalog before saving a token, then save one. | The refresh says GitHub needs a token and none is saved here; the page asks only for a token; after saving it, Refresh works. | |
| 6.15 | Rename the repository on GitHub, then refresh. | Reader says it was renamed or moved, and the novels stay. | |

## 7. Downloads and updates

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 7.1 | From the public catalog: Read Chapter 1, then Download to This Device. | Chapter 1 opens; the download shows progress and the novel reads offline afterwards. | |
| 7.2 | Start a large download on the iPhone, switch to another app for a minute, come back. | The download pauses in the background (no background transfer yet) and resumes where it stopped (server log: a `Range` request). | |
| 7.3 | Kill the app during a download, relaunch, download again. | It resumes from the partial file; the novel ends complete and verified. | |
| 7.4 | Publish a new revision of a followed novel (one new chapter, one revised, one removed); pull to check in Updates. | The novel lists as available with its counts; the update sheet shows what changes; Update applies it; the removed chapter stays readable, marked "No longer in source"; the reading place in the revised chapter is kept. | |
| 7.5 | Kill the app while an update is being applied (right after the download finishes). | After relaunch the novel reads either the old or the new revision completely, never a mix. | |
| 7.6 | Publish a novel with a chapter over 2 MiB. | Updates shows it as too large and downloads nothing. | |
| 7.7 | Fill the iPhone's storage to within a few MiB, then try a large download. | It is refused before downloading, saying there is not enough space. | |
| 7.8 | Daily check: leave a followed novel with a new revision published, put the app in the background, come back the next day on Wi-Fi; repeat on cellular with Wi-Fi only on, in Low Data Mode, and in Low Power Mode. | The check runs on Wi-Fi when the window becomes active; cellular with Wi-Fi only, Low Data Mode and Low Power Mode hold it off. | |
| 7.9 | On a new library, open Update settings, then turn "Notify About New Chapters" on and allow it. Let a check find new chapters. On a second install choose Don’t Allow, quit and reopen the app. | The switch reads off until permission is granted, and the system asks only when it is turned on. A later check posts a local notification naming the novel and its new chapters. After Don’t Allow the switch reads off and the warning, with Open Settings, is still there after the relaunch. | |
| 7.10 | Turn on automatic downloads, read a followed novel, publish a small update. | The next daily check downloads it on its own; a first download or an update over the limit is never automatic. | |

## 8. Sync between two devices (needs two devices)

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 8.1 | On the iPhone, Settings › Sync › Turn On Sync; on the iPad, choose iCloud at the welcome. | Both attach to iCloud; the iPad receives works, shelves, statuses, bookmarks and sources, but no downloaded text: novels read "Not on this device" with their covers (thumbnails fetched on demand). | |
| 8.2 | Download a novel on the iPad from its catalog; on the iPhone, read two chapters further than the iPad, then open the novel on the iPad. | The iPad offers to continue from the iPhone's chapter ("Continue from Chapter N?"); choosing it jumps there; declining keeps the iPad's place. A lead of one chapter or less asks nothing. | |
| 8.3 | Add a bookmark and a shelf on one device. | They arrive on the other within a minute while it is in front. | |
| 8.4 | Change Update settings on one device. | They change on the other too (they sync with the library; see Known limitations). | |
| 8.5 | Turn on the Mac with This Device Only at its welcome. | Nothing of the iCloud library appears on the Mac and nothing it does reaches iCloud. | |

## 9. Removal and Storage

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 9.1 | Remove a downloaded novel from the library on the iPhone while the iPad holds it downloaded too. | It leaves the library on both; its text is removed on the iPhone only; on the iPad it stays, listed in Storage as no longer in the library, until removed there. | |
| 9.2 | Remove a catalog on one device. | On each device its mirror and that device's token are forgotten; novels from it stay readable. | |
| 9.3 | On the Mac's This Device Only library, note the size of `Default-content/` (`du -sh`), then remove a large novel's download in Storage and wait a minute. | Storage reports the space freed and `du` shows it gone; reading the novel again offers a download. | |
| 9.4 | Do the same on the iPhone's iCloud library. | Downloads are freed the same way (the content store never syncs); Storage's totals match. | |
| 9.5 | Storage › clear the search index, then search the library. | Search offers to rebuild the index and finds the same hits after it. | |
| 9.6 | Storage › clear the cover cache. | Covers are drawn again on the next view, identical to before. | |
| 9.7 | Settings › About › Share Diagnostics; open the zip. | It holds counts and flags only (`works`, `sources`, `downloaded`, `syncChosen`), no titles, addresses or tokens. | |

## Known limitations

- Catalog downloads run in the foreground only: there is no background `URLSession` transport, so on iPhone a download pauses when the app leaves
  the screen and resumes with a `Range` request when it comes back.
- New and revised chapters cannot be told apart: the content store records no revision in which a chapter first appeared, so both show one
  "Updated" tag. Telling them apart needs a field in a new content registry version.
- Update settings (daily check, Wi-Fi only, notify, automatic downloads and their limit) sync with the library, so a phone and a Mac share one
  answer. Whether they should be per device is an open question for the owner.
- "Notify About New Chapters" reads as off until notification permission is granted on this device, though the choice itself syncs: a second device
  posts nothing until it is turned on there too (row 7.9).
- The welcome's This Device Only option says "Nothing leaves this device", while catalogs the owner adds are still asked for their files; the
  About screen says so, the welcome does not.
- Downloads do not sync between devices (`reader-sync.md`): each device downloads the novels it reads, and a novel imported from a file is imported
  again on each device.
