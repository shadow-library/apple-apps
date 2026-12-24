# Shadow Folio: architecture

Shadow Folio is a single-user workspace of pages, folders and databases. All of it lives in one encrypted-when-synced vault on the device; there is no server of ours. This document says how it is put together and which rules keep it correct. Setup, provider credentials and what has to be checked on a Mac are in [folio-setup.md](folio-setup.md).

## Layers

| Layer | Where | Holds |
|---|---|---|
| App | `Apps/Folio` | Screens, text views, file panels, PDF drawing, notifications |
| Core | `Packages/FolioKit`, module `FolioCore` | The model, every write, every derived read, import and export |
| Shared | `Packages/ShadowKit` | The vault store, encrypted sync and its providers, the design system, the app shell |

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
| `fo_conflict` | replaced text | See below |
| `fo_settings` | workspace | One record; choices about one device are defaults, never here |

A database is a page of variant `database`; its rows are pages whose container is that database, so a row opens as a full page. A template's page, and pages inside it, have a container chain that ends in the template and are never listed among the owner's pages.

Attachments are blobs of the same store (`FileReference`). A blob stays only while a record names its id, so a version lists its page's attachments even when its body is itself a blob.

### Rules

- Write only through a record type, which writes only the fields that changed. A rewritten field would beat another device's newer edit of it.
- One user action is one `FolioWorkspace.write`. Inside a write the index shows what it held when the write began, not the body's own changes.
- Ranks (`Rank`, `RankPlan`) order every list. Only a moved item gets a new rank, unless neighbours share one.
- A record can arrive before the change that created it, or name something that is gone. Reads are total: they repair a loop or a missing parent the same way on every device and write nothing.
- Trash is `trashed` on the page itself; what is inside follows. Only deleting forever purges, and a purged id can never be used again.
- What the trash held for its days is deleted for good only by a device that has just taken in everything its storage holds, and only by a time it can trust. Without one, the device's own clock has to have said the same the day before (`ExpiryClock`, `TrashExpiry`).
- What several devices make alike without knowing of each other (the starter pages, the page of a recurring template, a recovered page) is written with a clock older than any edit (`WriteStamp`), so nobody's work loses to it. An exact restore keeps the time its backup was made for the same reason.
- Computed values (rollups, formulas, the far side of a two-way relation, backlinks) are worked out when read and never stored.
- A name this build does not know (`StoredChoice.unknown`, extra members of a `StoredObject`) is shown as unsupported and written back unchanged.
- Schema version 1 is frozen in `Packages/FolioKit/Fixtures/schema/registry-v1.json`. Adding a kind or field raises `FolioSchema.version` and saves a new description beside it. New settings of a block, view, property or page layout go into their `StoredObject` and need no new version.

## The index

`FolioReconciler` keeps one table for each kind (`fo_index_*`), a table of links and a full-text table equal to the merged records, in the same transaction as every write and every sync. Each row depends on one record alone, so an index kept up to date equals one built from scratch, which a property test checks. A changed layout is rebuilt when the store opens. `IndexReads` is the only way the index is read.

Tables named `fo_local_*` belong to this device: they never sync, are created by the write that first needs them, are read only after checking that they exist, and are cleared with their owner.

## Editing and conflicts

The editor holds a `BlockTree`, the tree it was read as (`base`), and commits the difference (`BlockWrites.commit`) after a pause in typing, on every structural edit's own pace and when the page or the app goes away. When another device's change arrives, `BlockTree.rebased(from:onto:)` keeps what was edited here and takes everything else. Undo keeps `BlockPatch`es and changes a field only where it still has the value the edit gave it.

Text inside one block is one unit: there is no merging of characters. Each text carries how often each device changed it (`TextVersion`), so a text that was replaced by a device that had not seen it is recognized. The replaced text is kept as a `fo_conflict` record until the owner takes it back or lets it go. No words are lost silently.

When another device deleted a page for good while this one had restored it or still held edits of it that were not sent, `PageRecovery` puts what this device has of its text into a new page. What was sent before went with the page.

## Content bundles

`ContentBundle` is pages with everything that belongs to them, out of the store. Duplicating, templates, import, export and restoring a copy all read or write bundles: an importer makes one from files, an exporter turns one into files, and `BundleIDs` gives a copy new ids and rewrites every reference inside it.

## Sync and storage

Sync is ShadowKit's: end-to-end encrypted files in the owner's own iCloud, OneDrive, Google Drive, S3 bucket or folder, through one `StorageProvider` protocol. Folio keeps everything in the one main store, without routes, so its workspace can move between providers.
