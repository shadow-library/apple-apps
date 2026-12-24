# Hardware checklist: Shadow Folio on iPhone, iPad and Mac

Checks that need Xcode, a signed build, real devices or real accounts. The app was written on Linux, so section 1 comes before everything else. The UI-test flows in
`Apps/Folio/UITests` run against temporary workspaces with sync off and replace no row below. Rows marked "two devices" cannot be done by one.

Write the result of each check in its last column (pass, fail, or what happened instead), and note anything unexpected below the table.

| Run | Value |
| --- | ----- |
| Date | |
| Commit | |
| iPhone (model and iOS version) | |
| iPad (model and iPadOS version) | |
| Mac (model and macOS version) | |

## Record of runs

No run has been recorded yet.

| Date | Commit | Sections run | Failed or skipped rows |
| ---- | ------ | ------------ | ---------------------- |
| | | | |

## 1. First build

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 1.1 | `mise run bootstrap`, then build the scheme Folio for My Mac and for a simulator. | Both build without errors or warnings. | |
| 1.2 | `swift test --package-path Packages/FolioKit`, and `mise run test` in a checkout of `shadow-kit` at the version it pins. | All pass. | |
| 1.3 | `tuist test Folio --configuration UITest --platform macOS --no-selective-testing --skip-ui-tests`, then once on a simulator. | All pass. | |
| 1.4 | `mise run uitest -- --app Folio`. | All flows pass on iPhone, iPad and Mac. | |
| 1.5 | `mise run icons`, `mise run lint`, `mise run lint:graph`, `mise run check:build-options`. | Icons redraw with at most invisible differences; the rest passes. | |
| 1.6 | With `TUIST_DEVELOPMENT_TEAM` set, install on each device. | Signs and installs without manual entitlement edits; the name is Shadow Folio Dev. | |

## 2. Writing

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 2.1 | On the Mac, write a page of headings, lists, to-dos, a quote and code without the mouse. | The caret crosses blocks with the arrows and keeps its column; Return, Tab and Backspace do what the block calls for. | |
| 2.2 | Type Japanese or Chinese with an input method, in a block that starts with "- ". | Composing is never interrupted, and nothing is saved half-composed. | |
| 2.3 | Undo and redo typing, a format, a block move and a deletion, from the menu, with Command-Z and with the three-finger gesture. | One order across the whole page. | |
| 2.4 | Dictate a paragraph, and rewrite a selection with Writing Tools. | The words land in the block they were meant for, once. | |
| 2.5 | Drag blocks within a page, beside a block, into a toggle, and to a second window; drop a photo and a PDF from Finder or Files. | The line shows where they will land; nothing is lost, and Undo takes each back. | |
| 2.6 | Paste from a web page, from Notes, from Numbers and from a Markdown file. | Headings, lists, tables and links arrive as blocks. | |
| 2.7 | On an iPhone, use the bar above the keyboard, the slash menu and the mention menu near the bottom of the screen. | Menus stay above the keyboard, and the caret stays in view. | |
| 2.8 | Paste 5,000 paragraphs, then type at the top and scroll. | Typing and scrolling stay smooth. | |

## 3. Databases and templates

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 3.1 | Open each of the six layouts on iPhone, iPad and Mac, in a narrow and a wide window. | Nothing is clipped; the table's header and first column stay in place. | |
| 3.2 | Edit cells with the keyboard only, then paste a block from Numbers. | Values land in the right cells; the grid grows. | |
| 3.3 | Drag a card between board columns, a row to another day, and the end of a timeline bar. | The value changes to match, and Undo takes it back. | |
| 3.4 | Leave a daily recurring template on over midnight with the app open, then open a second device. | One page for the day, not two. | |

## 4. Accessibility and appearance

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 4.1 | Go through home, a page, a database and settings with VoiceOver, on iPhone and Mac. | Everything has a name; drags have an action that does the same. | |
| 4.2 | Set the largest accessibility text size, then Increase Contrast, Reduce Motion and Reduce Transparency. | Text wraps instead of being cut. | |
| 4.3 | Switch between light and dark with a page of every block open. | Colors follow at once, also inside text. | |
| 4.4 | Use a right-to-left system language. | Lists, toggles and tables mirror. | |

## 5. Sync (two devices)

Run 5.1 to 5.6 for iCloud, OneDrive and Google Drive. `folio-setup.md` says what each needs first.

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 5.1 | Choose the storage in onboarding on one device, write a page with a picture, then join from the other. | Sign-in returns to the app; the page and the picture arrive. | |
| 5.2 | Look at the storage in the provider's own web page. | Only encrypted files, in the app's own folder; Google Drive shows none, since that folder is hidden. | |
| 5.3 | Edit different paragraphs of one page offline on both, then go online. | Both edits are there. | |
| 5.4 | Edit the same paragraph offline on both, then go online. | The later one shows, and the other is offered under Conflicts. | |
| 5.5 | Put the app in the background for an hour while the other device writes, and lock the phone for some of it. | Changes are there soon after opening. | |
| 5.6 | Take back the app's access at the provider, then sign in again from Settings, once with another account. | The app says to sign in again; the other account is refused; nothing is lost. | |
| 5.7 | Move from one storage to another while the second device is offline, then bring it online. | The second device follows the move or says what to do; both hold everything. | |
| 5.8 | Disconnect, edit, then connect to a different storage. | Everything on the device is uploaded, old pages too. | |
| 5.9 | Restore with the recovery phrase on a device without iCloud Keychain. | The workspace opens. | |

## 6. Files

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 6.1 | Import a real Notion export (Markdown and CSV, and HTML) with nested pages, databases and pictures. | The preview counts match; what could not be kept is listed. | |
| 6.2 | Export the workspace in each format, and print a long page with a table. | Files open in other apps; the PDF has page numbers, whole table rows and working links. | |
| 6.3 | Make a full backup, delete the workspace, and restore it. | Pages, versions, templates and attachments are back. | |
| 6.4 | Open a `.foliobackup` and a `.foliopages` file from Finder and from Files. | The app offers to restore or import. | |
