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
| 1.4 | `mise run uitest -- --app Folio`. | All flows pass on iPhone, iPad and Mac. They have never run before, so expect to correct some. Look first at the Cancel of the save panel, the button that shows the sidebar on an upright iPad, and choices in pickers. | |
| 1.5 | `mise run icons`, `mise run lint`, `mise run lint:graph`, `mise run check:build-options`. | Icons redraw with at most invisible differences; the rest passes. | |
| 1.6 | With `TUIST_DEVELOPMENT_TEAM` set, install on each device. | Signs and installs without manual entitlement edits; the name is Shadow Folio Dev. | |
| 1.7 | Look first at the tests that never ran against the real frameworks and that the stand-ins cannot answer for: `BlockTextViewTests` and `BlockTextThemeTests`, which need real text views, `PDFRendererTests`, which needs Core Graphics, and in ShadowKit `DiagnosticsTests`, `ShellEntryButtonTests`, `SyncKeysTests` and `SyncSettingsTests`. | All pass. | |
| 1.8 | Open Accrue, Reader and Novel Forge with data made by a build from before Shadow Folio. | Each opens as before. Opening adds a column to its store, so do not go back to the older build with the same data. | |
| 1.9 | Inspect the iPhone app's `Info.plist` (`plutil -p` on the built `.app`). | `UIBackgroundModes` holds `remote-notification` and `fetch`, `BGTaskSchedulerPermittedIdentifiers` holds `dev.shadow.apps.folio.refresh` (Release: `com.…`), and `UIApplicationSupportsMultipleScenes` is true. | |

## 2. Writing

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 2.1 | On the Mac, write a page of headings, lists, to-dos, a quote and code without the mouse. | The caret crosses blocks with the arrows and keeps its column; Return, Tab and Backspace do what the block calls for. | |
| 2.2 | Type Japanese or Chinese with an input method, in a block that starts with "- ". | Composing is never interrupted, and nothing is saved half-composed. | |
| 2.3 | Undo and redo typing, a format, a block move, a deletion and a new icon, from the options menu, the Edit menu, with Command-Z, the bar above the keyboard and the three-finger gesture, in turns. | One order across the whole page, whichever of them is used, and a gray Edit menu once nothing is left. | |
| 2.4 | Dictate a paragraph, and rewrite a selection with Writing Tools. | The words land in the block they were meant for, once. | |
| 2.5 | Drag blocks within a page, beside a block, into a toggle, and to a second window; drop a photo and a PDF from Finder or Files. | The line shows where they will land; nothing is lost, and Undo takes each back. | |
| 2.6 | Paste from a web page, from Notes, from Numbers and from a Markdown file. | Headings, lists, tables and links arrive as blocks. | |
| 2.7 | On an iPhone, use the bar above the keyboard, the slash menu and the mention menu near the bottom of the screen; once more with a keyboard from the App Store. | Menus stay above the keyboard and its bar, and the caret stays in view. | |
| 2.8 | Paste 5,000 paragraphs, then type at the top and scroll. | Typing and scrolling stay smooth. | |
| 2.9 | Type fast through several blocks with Return and Backspace, and right after a Markdown shortcut such as "- ". | No letter is lost or lands in the wrong block. | |
| 2.10 | Look at the caret in an empty block, on a trailing empty line, in a long wrapped paragraph, and while making the window narrower and wider. | It sits on the right line, and no line is cut or leaves a gap. | |
| 2.11 | Ordinary clicks and text selection on the Mac, next to handles, in tables and in columns; then drag a handle over text. | Text takes the clicks; only a drag of a block shows drop lines. A click on a handle opens its menu. | |
| 2.12 | Escape from text, then arrows, Shift-arrows, Delete, copy, cut and paste; click into the title afterwards. | Whole blocks are selected and handled; the click ends the selection. | |
| 2.13 | The slash, @ and [[ menus, the floating format bar, the link editor and the date editor, near every edge of the window. | They stay on screen and never take the keyboard from the text; closing them gives it back. | |
| 2.14 | Tab, arrows and column widths in a table; scroll the page with the pointer over a wide table. | The caret goes from cell to cell; the page scrolls and the table only sideways. | |
| 2.15 | Open a link to a block far down, go back, then find words with Command-F and step through them. | The page opens at the block, comes back to where it was, and each match is marked and in view. | |
| 2.16 | A cover from Photos and from Files, moved with Reposition; a picture resized and aligned; Quick Look and Save a Copy. | Nothing jumps; the copy opens elsewhere. | |
| 2.17 | Open one page in two windows, on an iPad side by side, and type in both. Change the icon in one, undo it, and type in the other. Then tick a to-do in the window of the icon while the caret is in the other. | Both show the same text at once, with one undo order for the words. The icon can still be redone, only in its own window, until the tick there. | |
| 2.18 | Close the window, quit, and lock the phone right after typing. | The last words are there after opening again. | |
| 2.19 | Quit on the Mac, and leave the app on an iPhone, while characters of an input method are still composed. | The composed words are there after opening again. | |
| 2.20 | With an input method, compose in an empty line while a picture chosen for that line is still loading from iCloud. | The words stay, and the picture comes after them. | |
| 2.21 | With one page in two windows, switch between them without clicking into the text; press Return and use the Format menu. | Only the window in front changes, and neither scrolls. | |
| 2.22 | Type at once after Tab in a table, after a slash or mention choice, and after a small and a large paste. | Every key lands where the caret went. | |
| 2.23 | On an iPhone, tick a to-do with the keyboard away; then replace words from the “Replace with” field. | The keyboard stays away for the first and stays in the field for the second. | |
| 2.24 | Drop .txt, .md, .csv, .png and .pdf files from Finder and Files onto an empty line, below the last block and into an empty column; drop words and a web address there too. | Text becomes blocks, other files are attached with their own names and contents. | |
| 2.25 | Choose a page icon from Photos and from Files out of the icon popover, and cancel each once. | The picture becomes the icon; canceling changes nothing. | |
| 2.26 | Rewrite a paragraph with Writing Tools while another device changes the same paragraph. | The other text is offered under Conflicts. | |
| 2.27 | On an iPhone or iPad copy a PDF, then three files at once in the Files app, and paste them with the caret in a text and with a block selected. | Every file becomes an attachment. | |
| 2.28 | On the Mac press Command-Q while typing into a table cell, a date, a property’s name, a template’s name and the workspace’s name, without leaving the field; on an iPhone, swipe the app away. | What was typed is there after opening again. | |
| 2.29 | Change the icon, undo that, type a word, undo it and use Redo as often as it is offered; then the other way round: a word first, then the icon. | Only what was undone last comes back. What was given up for something new does not. | |
| 2.30 | Clear Formatting with Command-Backslash, from the Format menu, the floating bar and the bar above the keyboard (scroll it on an iPhone): on a few words, at a caret after bold words, in a caption, in a table cell, and on several selected blocks. | Marks and colors go in one step to undo; links and the kinds of the blocks stay. It is gray where there is nothing to clear. | |
| 2.31 | On an iPad with a hardware keyboard, press Shift-Command-Up and Shift-Command-Down with the caret in a text, in the middle of a page and in its first block. | The block moves, as from the Format menu. In the first block Shift-Command-Up selects text instead. | |
| 2.32 | On the Mac and on an iPad, open Color and Turn Into in the format bar, the menu of a block, the font of a page, and the templates beside New Row. | Every color shows its swatch, what is chosen its checkmark and the default template its star; the titles of the choices line up. | |
| 2.33 | On an iPhone or iPad with Apple Intelligence, hold a block’s handle and ask Apple Intelligence from the menu where it is offered. Close it, tap into a text, type, and drag the block. | The page takes the tap and the words at once, and the drag still shows where the block lands. | |
| 2.34 | On the Mac write in a paragraph near the top of a long page, scroll several screens away and go on typing. Do the same on an iPad with a hardware keyboard. | The page goes back to the caret and the letters arrive in the paragraph. Without a hardware keyboard, the one on screen may go away while scrolling, and a tap in the paragraph brings it back. | |
| 2.35 | On an iPhone, press Return on the keyboard of the screen at the end of a page’s title, in its middle and after a paste of two lines into it. | The caret goes to the first text, and the title stays one line without a space added at its end. | |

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
| 3.12 | Hold an arrow key on a card and on a timeline bar, with Shift and Option too. | The row moves once for each repeat, and Undo takes the steps back. | |
| 3.13 | On a Mac, an iPad and an iPhone, select rows of several groups and drag one of them to another group, on a board, a gallery, a table, a list and a timeline. Then drag a row between two others in a list without a sort. | All of them move, also in a sorted view; in the list a line shows where the row lands. | |
| 3.14 | In a list, click, Command-click, Shift-click and double-click a row, and drag one and several into another app. | A plain click still chooses; the other app gets the rows as text. | |
| 3.15 | Copy one empty cell and paste it over a filled one, on an iPhone. Then copy a table in another app and choose Paste in a cell's menu, on an iPhone and an iPad: allow it, refuse it, and once more with Paste from Other Apps set to Deny in the Settings app. | The cell is empty. When it is allowed the table lands; otherwise nothing changes, and a message says why and what to do. What was copied in the app itself raises no question. | |
| 3.16 | Edit a formula in the middle, and choose completions there. | The caret stays where the word was put. | |
| 3.17 | Drag a template’s variable into its page, a view tab, a template’s question and a template’s card. | Each starts by its button, and a plain click still works. | |
| 3.18 | Begin a row from a day of the calendar and from a column of the board, with a default template that asks a question. | After the form, the row is on that day and in that column. | |
| 3.19 | On iPhone and iPad, edit a cell, move a card, a calendar entry and a timeline bar, duplicate and delete a row; then use Undo and Redo in the page's options menu, on the database and on a row opened as a page. | The two are enabled only while there is something to take back or bring back, and go step by step, typing included. Shake and the three-finger gesture agree with them. The Undo in the message about a deleted row brings the row back even when a title was typed since. | |
| 3.20 | Choose a template under Settings > General > Quick Note Starts With, then Quick Note from the menu of the New button and with Control-Command-N; again with a template that asks questions, and after deleting it. | A page from the template opens; the questions come first; an empty page opens, and Settings says why. | |
| 3.21 | Once a later version stores something this one does not know (an icon, a cover, a choice in a picker, a cell’s value): look at it here, change it, and undo. | It says “Made by a newer version”; a cell asks “Replace this value?” first; Undo brings the unknown value back. | |
| 3.22 | Delete a property, an option, a view and a two-way relation, then open View Options > Recently Deleted on an iPhone (a sheet), an iPad and a Mac (a popover) and restore each, with VoiceOver too; use Undo in the message; restore one on a second device while the list is open. | Each row is read as one element, then its Restore button with its name; values, options, columns and filters are back; the list follows the other device; in a locked database Restore is dimmed. | |
| 3.23 | On an iPhone in both orientations, an iPad and a Mac, open a database that several pages link to, in every layout, and open “Linked from … pages” above its rows; then a folder with nothing in it that a page links to. | The links scroll inside the header, which never takes more than half of the height, and the rows keep scrolling by themselves; the folder shows them below its empty state. | |
| 3.24 | Drag a picture, a PDF, an archive and several files at once from Files on an iPad and from Finder onto the open panel of a file cell; then a row, a page and a block from another window of the app, and a sentence selected in another app. | The panel lights up, the files join the cell with their own names and contents, and Undo takes them out; what comes from the app itself and the sentence are refused. | |

## 4. Finding, moving and accessibility

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 4.1 | Go through home, a page, a database and settings with VoiceOver, on iPhone and Mac. | Everything has a name; drags have an action that does the same. In a page, the rotor finds its headings, and a block offers its actions while its text is read. | |
| 4.2 | Set the largest accessibility text size, then Increase Contrast, Reduce Motion and Reduce Transparency. | Text wraps instead of being cut. | |
| 4.3 | Switch between light and dark with a page of every block open. | Colors follow at once, also inside text. | |
| 4.4 | Use a right-to-left system language. | Lists, toggles and tables mirror. | |
| 4.5 | The sidebar on the Mac: click, arrow keys, type to select, Delete, and drag pages between, into and out of others and onto Trash and Favorites. | A click opens although the row can be dragged; the line shows where a page lands. | |
| 4.6 | Open Quickly (Mac and an iPad keyboard): type, arrows, Return, Command-Return, Escape. | The caret is in the field at once; Escape gives it back to the paragraph being written. | |
| 4.7 | Restore an older version, then Undo; restore while the page has unsaved typing. | Nothing typed is lost: it is in the version history. | |
| 4.8 | Every screen in a 320-point window and on a small iPhone, and every sheet on Mac, iPad and iPhone. | Nothing is clipped, and buttons stay above the keyboard. | |
| 4.9 | Scroll and type with about 10,000 pages open in the sidebar's outline. | It stays smooth. | |
| 4.10 | Open a found block with Command-Return from search and from Open Quickly, on the Mac and an iPad, with and without a window already on that page. | The window goes to the block; an open one comes to the front. | |
| 4.11 | Choose Light, Dark and System with several windows, sheets and menus open. | Everything changes at once. | |
| 4.12 | Go through onboarding, settings, import, export and backups with VoiceOver, with the largest text, at 320 points and in a right-to-left language. | Nothing is clipped or unnamed. | |
| 4.13 | On the Mac, use the Settings window with the main window open and closed. | Pages open and go back, the window fits each tab, and a notice always has a window to show in. With a workspace that cannot be opened, Settings says so and offers Try Again. | |
| 4.14 | Give the workspace an emoji, a symbol and a picture as its icon in Settings > General. | It shows beside the workspace's name in the sidebar and on an iPhone's first screen, on the other device too; pressing it opens General. | |
| 4.15 | On an iPhone, hold Command on a hardware keyboard, and open the menus of a page, of a database row and of a link to a page. | None of them offers a new window. | |
| 4.16 | On an iPad open New Window (Shift-Command-N), Open Page in New Window (from the menu bar or by holding Command), and Open in New Window from the menu of a link to a page. Then go to the Home Screen, stop the app in Xcode and open its windows again; swiping one away in the app switcher closes it for good. | Each opens a second window; each window comes back to its own place. | |
| 4.17 | On an iPad with two windows side by side: type in both, once with an input method composing in the one that stays and once in the other, and send the other to the background or close it; then watch the other device. | The window that stays goes on composing without a break, what was typed in the other one is saved at once, and sync goes on as long as one window is in front. | |
| 4.18 | On an iPad with two windows open a `.foliopages` file from Files, once with a sheet open in the window that gets it, which is then closed. | The import shows once, in the window that got the file or in the one that is left. | |
| 4.19 | On an iPad with a main window and a page window side by side, delete the workspace, press OK in one of them, and go through onboarding in either. | Both say what happened, OK in one closes both, both show the same page of onboarding, and both open the new workspace, the page window at home. | |
| 4.20 | As 4.19, with one of the two windows in the background until onboarding is over; then once with the other. | It opens the new workspace at home, not on a page that is gone. | |
| 4.21 | On an iPad, upright and on its side, hold a page in the sidebar and drag it beside another page, into one, out of it again, and onto Favorites, a tag and Trash. Then do the same in the first screen of an iPhone. | A line or a frame shows where the page lands, and it lands there. A hold without a move opens the page’s menu. | |
| 4.22 | On an iPad, open a page from a tag, from a link and from Settings > Data, and each time choose another place or page in the sidebar. | What was chosen shows its content at once, never a lasting spinner or an empty screen. | |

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
| 5.15 | Launch with an old page in the trash and no network; then with that page restored on the other device meanwhile. | Nothing is deleted before a sync has completed, and the restored page stays. | |
| 5.16 | Take the app’s access back at the provider and look at the device’s backup settings; then sign in again. | The workspace is part of the device’s own backup only while it does not sync. | |
| 5.17 | Stop a move to a drive half way, then move to the same drive again. | It goes into a new folder beside the first, and the other device joins that one. | |
| 5.18 | Join with iCloud Keychain off on the second device. | It waits for the key or the phrase, offers no starter pages, and opens the workspace afterwards. | |
| 5.19 | Stop onboarding on each of its pages, and once while it signs in, then launch again. | It asks again, and starter pages or a restored backup are there only once. | |
| 5.20 | Delete a synced workspace on one device, once with a forced quit in the middle. | The other device keeps everything; this one begins at the welcome, never with an empty workspace, and joining the same storage brings the workspace back. | |
| 5.21 | Download all attachments on the second device; stop it half way and try it offline. | It goes on where it stopped and says what is missing. | |
| 5.22 | In onboarding connect one drive, go Back from “Looking in your storage”, choose Use Another Storage…, disconnect and connect the other drive. | The cards come back, only the second drive stays signed in, and the ways to begin are offered once it has been read. | |
| 5.23 | In onboarding connect a drive on a network that lets nothing through, and press Back while it says it is looking at the storage. | The cards are there at once. | |
| 5.24 | In onboarding with VoiceOver, on an iPhone at the largest accessibility text size: go through every page, and wait for a workspace that needs a key. | Each new page is read from its start without a touch, and every button can be scrolled to. | |
| 5.25 | Restore a page from the trash and write on it offline, delete it for good on the other device and sync that one, then go online. | The page is back as a new one on both. Only the device that was offline lists it under Conflicts, until it is opened or dismissed there. | |
| 5.26 | Move from iCloud to a drive and back to iCloud while the second device is offline, then bring it online and follow. | Moving back is offered; the CloudKit console shows the zones `vault-default` and `vault-default-2`; the second device is led to the drive and on to iCloud; both hold everything, and a change on one still reaches the other without reopening the app. | |
| 5.27 | As 5.26, but delete the app's folder on the drive before the second device is online. | Following says that the workspace is not there; after Disconnect and turning sync on with iCloud, both hold everything, an edit made offline on the second device too. | |
| 5.28 | With the workspace on a drive, delete the app's iCloud data in the system settings, then move to iCloud. | The move goes through. | |
| 5.29 | With iCloud sync on, sign out of iCloud, sign in again with the same account. | Sync goes on by itself. | |
| 5.30 | Keep a page open on one device and type in it offline, while the other device deletes it for good. Then go online. | The page is back with every word, the open window goes on with it and a message says why; the other device shows it again too. With the page in two windows, both go on with it, and Back never leads to the deleted one. | |
| 5.31 | On an iPhone run a Debug build from Xcode with each storage in turn. Go to the Home Screen, change a page on the other device, pause in the debugger and enter `e -l objc -- (void)[[BGTaskScheduler sharedScheduler] _simulateLaunchForTaskWithIdentifier:@"dev.shadow.apps.folio.refresh"]`, then continue. After half a minute turn the network off and open the app. | The change is there although the app was not in front, and a change made in two places is listed under Conflicts. The console shows no crash and no complaint about a task that was not registered or not completed. | |
| 5.32 | As 5.31 with a slow network, and while the refresh runs pause again and enter `e -l objc -- (void)[[BGTaskScheduler sharedScheduler] _simulateExpirationForTaskWithIdentifier:@"dev.shadow.apps.folio.refresh"]`; then once more, but open the app while the refresh runs. | The refresh ends at once and the app is not killed; opened again, it syncs as usual and nothing is missing or there twice. | |
| 5.33 | Leave the app in the background for a day without Xcode, with Background App Refresh on, then off, and once with sync turned off. | With it on, some changes arrive without the app being opened, at times iOS chooses. With it off, or with sync off, nothing runs, and opening the app syncs at once. Sync Settings says that the system decides. | |
| 5.34 | On the Mac close every window but leave the app running, wait ten minutes, and change a page on the other device; once with iCloud and once with a drive. After some minutes turn the network off, choose New Window from the File menu, and quit. | The change arrived without a window: it is there when the new one opens. Quitting takes at most a few seconds. | |

## 6. Files

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 6.1 | Import a real Notion export (Markdown and CSV, and HTML) with nested pages, databases and pictures. | The preview counts match; what could not be kept is listed. | |
| 6.2 | Export the workspace in each format, save each file with the system's panel, and print a long page with a table, and one with a table of 20 columns, on iPhone, iPad and Mac. | The flows only cancel the save panel and never open the one for printing, so look at both here: a saved file is where it was put and opens in other apps; Print shows the system's panel with the pages in it, on the Mac each sheet in full size with nothing cut off; the PDF has page numbers, whole table rows and working links; the wide table goes on below with its first column repeated. | |
| 6.3 | Make a full backup, delete the workspace, and restore it. | Pages, versions, templates and attachments are back. | |
| 6.4 | Open a `.foliobackup` and a `.foliopages` file from Finder and from Files. | The app offers to restore or import. | |
| 6.5 | Look at a PDF of real notes in Preview: serif and monospaced text, emoji, right-to-left text, icons, covers, callouts, long and wide tables, centered pictures. | It looks like the page, nothing is cut, and table headings repeat. | |
| 6.6 | In that PDF, follow links to the web and between pages, the contents and the outline; read it with VoiceOver. | Each leads to its place; reading order, headings and picture descriptions are right. Tables are read as paragraphs. | |
| 6.7 | Print from the export sheet on iPhone, iPad and Mac (Command-P), portrait and landscape, and cancel once. | The system’s panel opens by itself over the sheet and leaves it as it was. | |
| 6.8 | Save and share a file of every kind. On iPhone and iPad also choose Share… and then Save to Files, for an export, a backup just made and one from the list in the settings. | Names and extensions are right, and each opens elsewhere. Save to Files asks for a place and the file is there afterwards; a backup from the list is named for the workspace and its day. | |
| 6.9 | Import files and a folder by the picker and by dropping them, from iCloud Drive too, with files not downloaded yet; cancel while it waits. | It waits for them, and canceling leaves nothing. | |
| 6.10 | Open .foliopages and .foliobackup files from Mail and Files with the app closed, open, and showing a sheet. | The right screen opens once, and no copy stays in the app’s Inbox. | |
| 6.11 | Stop a large import in the middle; then end the app during another. | No page of it is left after the next launch. | |
| 6.12 | Leave the app during a long import on an iPhone and come back. | The screen stays on while it works and locks as usual afterwards. | |
| 6.13 | Undo an import from its last page, and from the message after Open. | Its pages are gone; Undo in the next message brings them back. | |
| 6.14 | Leave automatic backups on over several days. | One backup a day, older ones thinned out, and none without need. | |
| 6.15 | Import the app’s own Markdown export into an empty workspace. | Pages, databases, links and attachments are as before. | |
| 6.16 | Import more than 100 pages with the disk full, then press Import Without a Backup after making room for the pages alone. | The first try stops before anything is added and says that no backup could be made; the second goes through. | |
| 6.17 | Drag a picture, a PDF, a Markdown file and a folder from Finder or Files onto the outlined place of the import sheet, on iPhone, iPad and Mac, in light and dark and with the largest text; on the Mac onto the sidebar too, once with another sheet open. Then drag a block, a page and a row of a database over both. | The place lights up and the review lists all of them, after the other sheet has closed; the app’s own drags open no import. The sidebar of an iPhone and an iPad is not expected to take files: note what it does. | |
| 6.18 | On the Mac with two windows, open a `.foliopages` file from Finder, once with a sheet open in the front window, which is then closed. | The import shows in the front window, or in the other one once that is closed. | |
| 6.19 | Restore a version whose attachments are only in the storage, close the sheet while it fetches them, and go offline. | An alert in the window says what happened. | |
| 6.20 | Make a large backup on an iPhone and try to swipe the sheet away. Restore it as a copy, force the app to quit half way, and open it again. Restore it once more on a nearly full device. | The sheet stays until the backup is done; no half copy is left in the workspace or the trash; the last says that there is not enough space and adds nothing. | |
