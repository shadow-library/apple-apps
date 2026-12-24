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
| 1.2 | `swift test --package-path Packages/FolioKit` and `swift test --package-path Packages/ShadowKit`. | All pass. | |
| 1.3 | `tuist test Folio --configuration UITest --platform macOS --no-selective-testing --skip-ui-tests`, then once on a simulator. | All pass. | |
| 1.4 | `mise run uitest -- --app Folio`. | All flows pass on iPhone, iPad and Mac. | |
| 1.5 | `mise run icons`, `mise run lint`, `mise run lint:graph`, `mise run check:build-options`. | Icons redraw with at most invisible differences; the rest passes. | |
| 1.6 | With `TUIST_DEVELOPMENT_TEAM` set, install on each device. | Signs and installs without manual entitlement edits; the name is Shadow Folio Dev. | |
| 1.7 | Look first at the tests that never ran anywhere: `BlockTextViewTests`, `BlockTextThemeTests` and `TextPartsTests`, which need real text views, and in ShadowKit `SyncDriveSettingsTests`, `SyncStorageChooserTests` and `SyncSettingsTests`. | All pass. | |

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
| 2.9 | Type fast through several blocks with Return and Backspace, and right after a Markdown shortcut such as "- ". | No letter is lost or lands in the wrong block. | |
| 2.10 | Look at the caret in an empty block, on a trailing empty line, in a long wrapped paragraph, and while resizing the window. | It sits on the right line, and no line is cut or leaves a gap. | |
| 2.11 | Ordinary clicks and text selection on the Mac, next to handles, in tables and in columns; then drag a handle over text. | Text takes the clicks; only a drag of a block shows drop lines. A click on a handle opens its menu. | |
| 2.12 | Escape from text, then arrows, Shift-arrows, Delete, copy, cut and paste; click into the title afterwards. | Whole blocks are selected and handled; the click ends the selection. | |
| 2.13 | The slash, @ and [[ menus, the floating format bar, the link editor and the date editor, near every edge of the window. | They stay on screen and never take the keyboard from the text; closing them gives it back. | |
| 2.14 | Tab, arrows and column widths in a table; scroll the page with the pointer over a wide table. | The caret goes from cell to cell; the page scrolls and the table only sideways. | |
| 2.15 | Open a link to a block far down, go back, then find words with Command-F and step through them. | The page opens at the block, comes back to where it was, and each match is marked and in view. | |
| 2.16 | A cover from Photos and from Files, moved with Reposition; a picture resized and aligned; Quick Look and Save a Copy. | Nothing jumps; the copy opens elsewhere. | |
| 2.17 | Open one page in two windows and type in both. | Both show the same text at once, with one undo order. | |
| 2.18 | Close the window, quit, and lock the phone right after typing. | The last words are there after opening again. | |

## 3. Databases and templates

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 3.1 | Open each of the six layouts on iPhone, iPad and Mac, in a narrow and a wide window. | Nothing is clipped; the table's header and first column stay in place. | |
| 3.2 | Edit cells with the keyboard only, then paste a block from Numbers. | Values land in the right cells; the grid grows. | |
| 3.3 | Drag a card between board columns, a row to another day, and the end of a timeline bar. | The value changes to match, and Undo takes it back. | |
| 3.4 | Leave a daily recurring template on over midnight with the app open, then open a second device. | One page for the day, not two. | |
| 3.5 | Drag rows in every layout to an edge and hold; press Escape in the middle of a drag. | The content scrolls while the pointer rests; after Escape nothing has moved. | |
| 3.6 | Long press a card, a calendar bar and a table's title cell on iPhone and iPad. | The menu opens, and moving on starts the drag instead. | |
| 3.7 | The timeline: today in the middle at first; change the scale, go to the next period, use Adjust Dates on touch. | It keeps its place, and pulling an end does not scroll the page. | |
| 3.8 | Write a formula with completions, make a mistake, then fix it. | Tab accepts, the error leads to its place, the preview follows. | |
| 3.9 | Scroll and edit a table with several thousand rows, and an inline database in a long page. | It stays smooth. | |
| 3.10 | Fill in a template's form by keyboard with a required answer missing. | The question scrolls into view and has the keyboard. | |
| 3.11 | In a time zone far from GMT, set a repeating template's first day. | The chosen day is the one stored and the first of the next pages. | |
| 3.12 | On iPhone and iPad, edit a cell, move a card, a calendar entry and a timeline bar, duplicate and delete a row; then use Undo and Redo in the page's options menu, on the database and on a row opened as a page. | The two are enabled only while there is something to take back or bring back, and go step by step, typing included. Shake and the three-finger gesture agree with them. The Undo in the message about a deleted row brings the row back even when a title was typed since. | |
| 3.13 | Choose a template under Settings > General > Quick Note Starts With, then Quick Note from the menu of the New button and with Control-Command-N; again with a template that asks questions, and after deleting it. | A page from the template opens; the questions come first; an empty page opens, and Settings says why. | |

## 4. Finding, moving and accessibility

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 4.1 | Go through home, a page, a database and settings with VoiceOver, on iPhone and Mac. | Everything has a name; drags have an action that does the same. | |
| 4.2 | Set the largest accessibility text size, then Increase Contrast, Reduce Motion and Reduce Transparency. | Text wraps instead of being cut. | |
| 4.3 | Switch between light and dark with a page of every block open. | Colors follow at once, also inside text. | |
| 4.4 | Use a right-to-left system language. | Lists, toggles and tables mirror. | |
| 4.5 | The sidebar on the Mac: click, arrow keys, type to select, Delete, and drag pages between, into and out of others and onto Trash and Favorites. | A click opens although the row can be dragged; the line shows where a page lands. | |
| 4.6 | Open Quickly (Mac and an iPad keyboard): type, arrows, Return, Command-Return, Escape. | The caret is in the field at once; Escape gives it back to the paragraph being written. | |
| 4.7 | Restore an older version, then Undo; restore while the page has unsaved typing. | Nothing typed is lost: it is in the version history. | |
| 4.8 | Every screen in a 320-point window and on a small iPhone, and every sheet on Mac, iPad and iPhone. | Nothing is clipped, and buttons stay above the keyboard. | |
| 4.9 | Scroll and type with about 10,000 pages open in the sidebar's outline. | It stays smooth. | |
| 4.10 | Give the workspace an emoji, a symbol and a picture as its icon in Settings > General. | It shows beside the workspace's name in the sidebar and on an iPhone's first screen, on the other device too; pressing it opens General. | |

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
| 5.10 | Edit two cells of one table row offline, one on each device; then the same cell on both. | Both cells are kept; for the same cell, Conflicts names the table cell and Show on Page goes to its row. | |
| 5.11 | OneDrive and Google Drive: close the sign-in page, refuse the permission, and on the Mac leave the browser open and press Stop Signing In. | Closing says nothing, refusing shows an error, and the app is never stuck. | |
| 5.12 | Sign in to OneDrive from a Debug build, whose bundle id is `dev.shadow.apps.folio`. | The page returns to the app all the same. | |
| 5.13 | Open the app offline with each drive. | The workspace opens and is not shown as signed out. | |
| 5.14 | A work or school Microsoft account. | Uncertain: an administrator may have to approve it, and its change feed is untested. | |
| 5.15 | Restore a page from the trash and write on it offline, delete it for good on the other device and sync that one, then go online. | The page is back as a new one on both. Only the device that was offline lists it under Conflicts, until it is opened or dismissed there. | |

## 6. Files

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 6.1 | Import a real Notion export (Markdown and CSV, and HTML) with nested pages, databases and pictures. | The preview counts match; what could not be kept is listed. | |
| 6.2 | Export the workspace in each format, and print a long page with a table. | Files open in other apps; the PDF has page numbers, whole table rows and working links. | |
| 6.3 | Make a full backup, delete the workspace, and restore it. | Pages, versions, templates and attachments are back. | |
| 6.4 | Open a `.foliobackup` and a `.foliopages` file from Finder and from Files. | The app offers to restore or import. | |
| 6.5 | Import more than 100 pages with the disk full, then press Import Without a Backup after making room for the pages alone. | The first try stops before anything is added and says that no backup could be made; the second goes through. | |
