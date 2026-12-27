# Shadow Folio: architecture

Shadow Folio is a single-user workspace of pages, folders and databases. All of it lives in one encrypted-when-synced vault on the device; there is no server of ours. This document says how it is put together and which rules keep it correct. Setup, provider credentials and what has to be checked on a Mac are in [folio-setup.md](folio-setup.md).

## Layers

| Layer | Where | Holds |
|---|---|---|
| App | `Apps/Folio` | Screens, text views, file panels, PDF drawing |
| Core | `Packages/FolioKit`, module `FolioCore` | The model, every write, every derived read, import and export |
| Shared | [`shadow-kit`](https://github.com/shadow-library/shadow-kit), pinned by exact version | The vault store, encrypted sync and its providers, the design system, the app shell |

`FolioCore` imports no UI framework. The app writes no record itself: it calls the core's writers and observes the core's reads.

## The model

Everything is a record of one of twelve kinds in one store (`FolioSchema`, version 1). A record's fields merge one by one, the later write winning, so what is one field is one unit of merging.

| Kind | One for each | Notes |
|---|---|---|
| `fo_page` | page, folder, database, database row | `place` holds container, parent and rank in one field, so a move is never half applied |
| `fo_block` | block | `place`, `type`, `text`, `attributes` and `checked` merge separately |
| `fo_tag`, `fo_page_tag` | tag, tag on a page | |
| `fo_property`, `fo_option`, `fo_view` | database column, select choice, view | Choices are records, so two devices can each add one |
| `fo_cell` | filled cell | Keyed by row and property, so two cells of one row merge |
| `fo_template` | template | Its content is a real page in the container `template`, edited like any other |
| `fo_version` | page snapshot | Small ones inline, large ones in a blob; lists every attachment it names |
| `fo_conflict` | replaced text of a block, caption or cell | See below |
| `fo_settings` | workspace | One record; choices about one device are defaults, never here. The template Quick Note starts with is looked up when it is used, so a deleted one leaves an empty page |

A database is a page of variant `database`; its rows are pages whose container is that database, so a row opens as a full page. A template's page, and pages inside it, have a container chain that ends in the template and are never listed among the owner's pages.

Attachments are blobs of the same store (`FileReference`). A blob stays only while a record names its id, so a version lists its page's attachments even when its body is itself a blob.

### Rules

- Write only through a record type, which writes only the fields that changed. A rewritten field would beat another device's newer edit of it.
- One user action is one `FolioWorkspace.write`. Inside a write the index shows what it held when the write began, not the body's own changes.
- Ranks (`Rank`, `RankPlan`) order every list. Only a moved item gets a new rank, unless neighbours share one.
- A record can arrive before the change that created it, or name something that is gone. Reads are total: they repair a loop or a missing parent the same way on every device and write nothing.
- Trash is `trashed` on the page itself; what is inside follows. Only deleting forever purges, and a purged id can never be used again. A purge says what its device had seen (`purge(_:statingSeen:)`), so that work it knew nothing of is not lost with the page (see [Editing and conflicts](#editing-and-conflicts)).
- What the trash held for its days is deleted for good only by a device that has just taken in everything its storage holds, and only by a time it can trust. Without one, the device's own clock has to have said the same the day before (`ExpiryClock`, `TrashExpiry`). So the words on screen promise the shortest stay, never the day, and `TrashReach` counts by the same rule what a shorter stay would take.
- What several devices make alike without knowing of each other (the starter pages, the page of a recurring template, a recovered page) is written with a clock older than any edit (`WriteStamp`), so nobody's work loses to it. An exact restore keeps the time its backup was made for the same reason.
- Computed values (rollups, formulas, the far side of a two-way relation, backlinks) are worked out when read and never stored.
- A duplicated row brings the links it holds itself, not those it shows from the far side of a two-way relation. They are in the cells of other rows, and writing those for a copy could put back what another device changed there.
- What a newer version wrote is shown as far as this one knows it and written back unchanged (see [What a later version may write](#what-a-later-version-may-write)).
- Blocks and pages can be nested to any depth: a file can say so, and so can what two devices moved into one another. A page keeps that depth when it is stored, shown, duplicated, restored and backed up, and whatever goes over a `BlockTree` or over pages in pages there is a loop. Everywhere else blocks are `BlockBranch`es, which go at most `FlatBranches.deepest` (32) levels deep: a copy to the clipboard, a template, an import and an export put what is deeper beside its parent and keep all words. What goes over branches may call itself, but has to fit the 512 KB stack of a worker thread on Apple’s systems in a debug build (`DeepNestingTests`, `SmallStack`); a thread on Linux has 8 MB, so a test that only runs there on its own thread proves nothing.
- Schema version 1 is frozen in `Packages/FolioKit/Fixtures/schema/registry-v1.json`. Adding a kind or field raises `FolioSchema.version` and saves a new description beside it. New settings of a block, view, property or page layout go into their `StoredObject` and need no new version.

### What a later version may write

Two devices of one owner seldom update at the same moment, so a version has to bear what a later one writes. The rule of the reads is one: **a member is written back as it came for as long as what this build reads in its place is unchanged.** An owner who edits one part loses nothing a newer version wrote in another, and one who sets the very part this version could not read wins.

- An object behind typed properties (`StoredObject`: a block's attributes, a property's config, a view's options, a page's layout) keeps its members as they are and reads through them.
- An object that is a value of its own (`OpenObject`: a place, a block's text, a file, a form's question, a repeat rule, a section's condition, a sort, a grouping, a column, a filter's condition) and the style of a span (`InlineStyle`) carry what they could not read as a `StoredRest`.
- A field that is one value of several kinds (`Kept`: an icon, a cover, a color, a status group) carries the form it was stored in.
- A name that stands alone is a `StoredChoice`; a kind of cell value, filter part, field or conflict place that is not known is a case `unknown`.

Reads say where something is that this version does not know:

| Not known | Here it is | Said by |
|---|---|---|
| A filter's condition, operand or kind of group | left out, like a condition that cannot be asked | `FilterNode.unknown`, `holdsUnknown`, `ViewRecord.unknownParts` |
| The field of a sort, grouping, column, date or calculation; how a date is grouped | left out; a board groups by what it falls back to, a date by month | `FieldKey.unknown`, `ViewRecord.unknownParts`, `GroupingRule.hasUnknownGranularity` |
| A view's layout, card size, preview, scale, icon or a column's calculation | a table; the usual one; none | `ViewRecord.layout`, `unknownParts`, `ViewOptions.hasUnknown…` |
| A property's type; what a rollup looks up or works out; a cell's value | `ComputedValue.unsupported`, read-only until another value takes its place | the value itself, `PropertyConfig.holdsUnknownRollup` |
| How a number is written | plain | `PropertyConfig.hasUnknownNumberStyle` |
| The color of a tag, option or block, an option's part of the work | gray, none; the option shows in the first part and no row is put on it for that part | `hasUnknownColor`, `hasUnknownGroup` |
| A question's type | a text question | `FormField.unknownType` |
| How often a template repeats | due on no day | `RecurrenceRule.unknownFrequency` |
| A section's condition | the section stays | `BlockAttributes.holdsUnknownCondition`, `TemplateInspection.sectionsWithUnknownCondition` |
| The type of a block, the variant of a page or a template | its words and name; a template of an unknown variant is listed and not used | `StoredChoice.unknown` |
| The icon of a page, template or callout, a page's cover | none | `hasUnknownIcon`, `hasUnknownCover` |
| A page's font, a block's alignment | the usual one | `PageLayout.hasUnknownFont`, `BlockAttributes.hasUnknownAlignment` |
| A page's container | at the top of the workspace | nothing: the page is there to be moved |
| A mark, color, font or link of text | plain words | nothing: it is decoration, and the words are there |

Where one of these can be edited, the app says so in one wording, `NewerVersion` and `NewerNote` in `Apps/Folio/Sources/Shared`, and shows what this version makes of it only as such. A picker has a line of its own for it (`StoredPick`) and a sheet holds it as a `StoredDraft`, so that nothing is chosen until the owner chooses it, also what is shown in its place: `setGranularity`, `setType` and `setFrequency` write that, where setting the property to what it already reads as would change nothing. A cell asks before its value is replaced, and a click, a key or a drag that would replace it does nothing and says why.

Ids inside what is not known are followed by their form (a lowercase UUID, wherever it stands): a copy renames them, merging tags or options replaces them, and a version keeps the blobs it names.

What a later version has to keep to in return, or this one cannot read its records at all:

- It may add members, names and kinds. It never changes the JSON type of what is there, and never leaves out what a value cannot be without: `in` and `rank` of a page's place, `page` and `rank` of a block's, `t` of a span, `text` of a block's text, `field` of a sort, grouping or column, `key` of a question, `frequency` and `start` of a repeat rule, `blob` of a file.
- Ids, ranks, the counts of a text's version and a mark being one small letter are frozen formats. Null means not there.
- An added member has to be safe to ignore. One that changes what the value beside it means needs a new operator, frequency, type or kind instead, which this version then leaves out as a whole.
- A cell's value and a filter's group have one member, which names the kind. With another beside it they are of a kind this version does not know.
- An icon, a cover, a cell's value and a filter's condition are one value each: the owner setting another replaces all of it.
- What belongs to a block goes into its attributes. A member beside a block's text or place outlives edits, moves, the merge and a copy of its page, but a copy of the block alone and a version of the page are without it.
- A new kind or field of the schema is kept by the store and carried on by sync, but older versions copy pages without it.

## The index

`FolioReconciler` keeps the `fo_index_*` tables equal to the merged records, in the same transaction as every write and every sync. Each row depends on one record alone, so an index kept up to date equals one built from scratch, which a property test checks. A changed layout is rebuilt when the store opens. `IndexReads` is the only way the index is read.

| Table | Holds |
|---|---|
| `fo_index_<kind>` (`fo_index_page`, `fo_index_block` …) | The live records of each of the twelve kinds: owner, parent, rank and members |
| `fo_index_link` | Which page points to which, from text, blocks and relation cells |
| `fo_index_text`, `fo_index_search` | The words of every title, summary, block and cell, and the trigram index over them |
| `fo_index_removed` | What each removed record hung from, since the kinds' tables hold live records only, deleting a page for good has to reach what was removed from it before, and a database lists what can be restored (`DeletedDatabaseParts`) |
| `fo_index_fault` | The records this build cannot read, each with the reason, so that they can be counted without loading the workspace |
| `fo_index_layout` | The fingerprint of the layout the tables were made with |

Tables named `fo_local_*` belong to this device: they never sync, are created by the write that first needs them, are read only after checking that they exist, and are cleared with their owner.

| Table | Holds | Cleared |
|---|---|---|
| `fo_local_fold` | The folded blocks of each page | with the page or block, by the daily upkeep (`FoldStore.cleanUp`) |
| `fo_local_recent` | When each page was last opened, 100 at most | when the page is deleted, by the next page opened, or by the owner |
| `fo_local_import` | The outermost pages of an import that is still being written, which stand in the trash until it is done | when it ends, or by the upkeep after the process ended first (`Importer.cleanUp`) |
| `fo_local_copy` | What a restore has put in place and not brought to its end: the outermost pages of a copy, which stand in the trash until it is done, the pages of its templates, and attachments no record names yet | when it ends, or by the upkeep after the process ended first (`UnfinishedCopies.cleanUp`) |
| `fo_local_upkeep` | When each upkeep step last ran | never; one row for each step |
| `fo_local_lost_text` | Texts a sync replaced or removed that `ConflictKeeper` has not settled yet | once each is settled |
| `fo_local_lost_record` | What another device deleted for good without having seen all that was done to it, until `PageRecovery` has made it anew, and pieces of a page whose own deletion is still to come | once the page is made anew, or found to have gone knowingly |
| `fo_local_recovered` | The new pages it made, until the owner has seen them | when they are opened or dismissed in the list of conflicts, or deleted (`RecoveredPages`) |
| `fo_local_expiry` | When this device first found each thing in the trash too old, where no server vouches for the time | when the thing goes, or is young enough again (`TrashExpiry`) |

## Editing and conflicts

The editor holds a `BlockTree`, the tree it was read as (`base`), and commits the difference (`BlockWrites.commit`) after a pause in typing, on every structural edit's own pace and when the page or the app goes away. When another device's change arrives, `BlockTree.rebased(from:onto:)` keeps what was edited here and takes everything else. Words typed over a text that arrived before the text view showed it count as written without having seen it. Undo keeps `BlockPatch`es and changes a field only where it still has the value the edit gave it.

A text is one unit: there is no merging of characters. A text is a block's own, a caption or one cell of a table row. Each carries how often each device changed it (`TextVersion`), so a text that was replaced by a device that had not seen it is recognized. A block's own text has its version beside it (`text` holds `{"text", "version"}`). The captions and cells have theirs in the attributes they are part of, under `versions`, laid out like the texts: `{"caption": <version>, "cells": {"<column>": <version>}}`. Whichever device's attributes win a merge, the versions of its texts come with them. A caption or cell nobody changed since its block was made has no version, and a page without concurrent edits gets no write from any of this.

All attributes of a block are one field, so the later of two devices takes the whole field: a device that changed one cell of a row takes away what another wrote in the cell beside it. What a sync takes away is noted in `fo_local_lost_text`, since a record cannot be written from inside a sync, and `ConflictKeeper` settles each note:

- Where the lost text is newer than the one in its place, because only one device had changed it, it is **put back** with the version it had. Every device that notices writes the same, and one that sees it has nothing left to write.
- Where two devices changed the same text without having seen each other's, the later stays and the other is **kept as a conflict**, a `fo_conflict` record that says the block, the `place` (absent for the block's own text, `"caption"`, or `{"cell": "<column>"}`) and the words, until the owner takes them back or lets them go.
- Where the words are the same, or the device had seen them, there is nothing to settle. A caption or cell this version cannot read is left to the devices that can.

A block's removal says which texts the owner saw go: `removed` holds `{"seen": <version>, "attributes": <versions of the captions and cells>}` (`BlockRecord.remove`). A text another device was still writing is not among them and is kept as a conflict, a cell in a removed row included. Removing a column empties its cells, which is an edit of each like any other: a cell another device typed in later brings the column back, and one it typed in earlier is kept as a conflict whose words, once taken, bring the column back.

The other attributes are last writer wins, as is everything that is not words: a color, an icon, the width of a picture or a column, the language of code, a table's columns and headers, the condition of a section. Two devices that change such a setting of one block at once keep the later one's attributes, and the earlier one's setting is gone without a notice, whether they changed the same setting or two different ones. So are a page's title, icon and cover and a row's values, each of which is a field or a record of its own and only competes with itself. No words of a block are lost silently.

When a page is deleted for good, that takes away only what the deleting device had seen. `LostPages` compares, inside the sync, what each deletion says was seen with what is here. A page that somebody had edited, restored or moved out of the trash meanwhile is noted in `fo_local_lost_record`, and `PageRecovery` makes it anew with everything on it: its blocks, cells and database, its conflicts and its versions. The new ids derive from the old ones and are written with a clock older than any edit, so every device that notices makes the same page. The clock's replica derives from the record as it is written, so two devices with different words for one line write two clocks, and a later deletion says which of them it had seen. Where another device deletes that one too before it knew of all on it, it goes on the same way, under ids derived once more. It comes back in the trash where the owner had thrown it away after the edit, on the device that made it. Pages that were inside it go where it went. A row or a template brings the database it needs, also while that is still here in the trash because its own deletion, sent after everything in it, has not arrived. A long page is deleted in several writes, so an editor can save into one whose blocks are half gone: such a block goes on under an id derived from its spent one (`BlockWrites.renewed`), and comes back as that one alone. Words an open editor had not saved when the deletion came go into the same page (`EditorSaver.rescue`), and the window goes on with it (`IndexReads.successor(of:)`). Links from other pages still name the old page. Every device that makes such a page lists it with the conflicts (`RecoveredPages`) until the owner has opened or dismissed it there; the others only see a new page.

This needs a device that held the edit when the deletion arrived. An edit whose device never syncs again is known to the others only as a change to something that is gone, which `WorkspaceHealth` counts.

## Undo

The text of a page has a history of its own, in its `EditorState`, which every window that shows the page shares. What else is done on a page (its title and icon, a row, a cell, a card that moved) is a step of the window it was done in (`PageSteps`). To the owner the two are one history: a clock they share (`PageSteps.now`, `EditorState.stepMark`) notes when each step was made or redone and when it was undone, Undo takes the step that was done last, and Redo the one that was undone last (`UndoTurn`). Everything that offers Undo asks the window's `PageSteps`: the page's options menu, the bar above the keyboard, Command-Z in a text or with blocks selected (`PageUndoManager`), and the message after a deletion.

Something new in one of the two forgets what was undone in the other as well. With one page in two windows:

- The words are one history. Undo takes back the last thing done in the text, whichever window it was typed in, and new words forget the undone ones in both.
- Everything else belongs to its window. The other window neither undoes it nor offers it again.
- Something new forgets what was undone in its own window only. A page step of the other window that was undone can still be redone there. Words that were undone before a new icon cannot be redone in the window of the icon, but still in the other one, since their text is not only its own.

Moving the caret, folding, saving and what other devices change are no steps, and take nothing away. A step that another device left nothing of is passed over, for the one before it in the order of the window, whichever history that is in. Typing goes on as one step only while nothing else is done or undone in between and the caret stays in its window. A page that is locked offers no steps of its text.

The window's own `UndoManager`, which the Mac's Edit menu, the shake and the gestures ask while no text has the caret, is told of every step made in the window, of the text too (`StepManager`). It has an entry for each, and `PageSteps` undoes through it wherever its next entry is the step whose turn it is, so its order stays the same as the page's. Where it is not, since words typed into a field are the manager's and no step of the page, `PageSteps` takes the step back beside it, and the entry is gone. The system's manager goes on offering a step whose target is taken out while it undoes, so no entry is ever taken out: one that is gone is undone or redone while it stands for nothing once it is what the manager takes next (`sweep`), and until then it stands for whichever step is next. After a redo for which nothing is registered it keeps an empty step to undo, so such a redo leaves an entry that is gone from the start (`mark`). Each step carries its entry in the manager's user info, since the words of a field can have the same name and place. Leaving a page empties the window's history, but not the text's. The settings of a database's view are not undone.

Deleting a property, an option or a view of a database says so with an Undo of its own, and after that the way back is Recently Deleted in the view's options. `DeletedDatabaseParts` is what that list shows. A removed property, option or view keeps its record until its database is deleted for good, and a removed property its options, its cells and its place in every view, so restoring one takes `removed` off and puts a number after its name if another part has the name by then. When it went is the clock of `removed`; a backup writes it with a clock of its own, and then no day is shown. A relation is listed once: the app brings both sides back (`restoreProperty(_:withOtherSide:)`), as only one of them holds the links, and an option of a deleted property is listed only once that property is back. Where two devices each deleted one of two views, none is left, and the database shows a table of its own until one is restored.

## Content bundles

`ContentBundle` is pages with everything that belongs to them, out of the store. Duplicating, templates, import, export and restoring a copy all read or write bundles: an importer makes one from files, an exporter turns one into files, and `BundleIDs` gives a copy new ids and rewrites every reference inside it.

Every way out reads through `Exporter` or `Backup`, every way in writes through `Importer` or `BackupRestorer`. An import is planned first (`Importer.plan`, which writes nothing) and written in parts that stand in the trash until the last one, so one that was cut off never shows half a workspace; `Importer.cleanUp` clears it away. A Markdown export carries `folio.json` (`ExportSidecar`) for what Markdown cannot say, valid for a page only while its file still has the digest it was written with. `.foliobackup` and `.foliopages` hold the records themselves, with those this build cannot read. What each format keeps and loses is in [folio-files.md](folio-files.md).

## Opening the app

`FolioVaultModel` opens the workspace, and `FolioRootView` shows onboarding while this device has no answer to where it is kept (`OnboardingAnswer`, a default of the device and never a record). The order after that matters, and `FolioAppDelegate.workspaceOpened()` keeps it: a deletion that was cut off is finished first, then the services are built so that windows can show the pages, then sync is launched, and only when it has looked at the storage does `UpkeepRunner.beginSteps()` let upkeep make recurring pages and empty the trash. `ConflictKeeper` listens from the start. Daily backups follow the day (`AutomaticBackups`).

An iPad and the Mac have several windows on the one workspace. A window keeps its own place, sheets and undo of page steps (`FolioWindowModel`), and an open page is shared (`PageEditors`). Sync follows the app and not a window: it stops being in front only when the last window has left. In columns every place chosen in the sidebar gets a detail stack of its own (`FolioNavigator.change`); on an iPad the system may not start the root of one that replaced a stack with a page on it, and `DetailRoots` then gives it a new stack. A window that leaves beside another ends only its own input-method composition and has everything unsaved written (`FolioAppDelegate.left(_:)`). A file the system opens belongs to the window that got it (`IncomingFiles`), and to any other once that one has closed.

## Sync and storage

Sync is ShadowKit's: end-to-end encrypted files in the owner's own iCloud, OneDrive, Google Drive, S3 bucket or folder, through one `StorageProvider` protocol. Folio keeps everything in the one main store, without routes, so its workspace can move between providers.

On iPhone and iPad a background refresh (`SyncRuntimes.refreshInBackground`) syncs once now and then when iOS allows it, whatever the storage. Between the download and the last upload it runs `UpkeepRunner.settle()`, so that a replaced text is kept and a page that must come back does, before the app is stopped again. On the Mac the app delegate keeps sync in front for as long as the app runs, with or without a window.

Moving copies the workspace and leaves the old copy, still encrypted, with a notice that leads the other devices on. It can also move back: iCloud and the drives each have a list of places (iCloud zones, folders of a drive), a move takes the first empty one, and a device that connects joins the workspace where it is in use. So a workspace that went from iCloud to a drive and back is in the zone `vault-default-2`, and a device that knows only the first zone follows the notices there. If it cannot, because a copy between them was deleted, the owner disconnects it and connects it to the storage in use, where it sends what it holds. A folder and an S3 bucket have one place each, the one the owner names, so there a move back needs another folder or bucket, or the old copy deleted first; the app says so before anything is copied.
