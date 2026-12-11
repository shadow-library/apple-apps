# Shadow Reader sync

Shadow Reader keeps two stores per library (`ReaderStores`): the main store (`Default/vault.sqlite`) with the library's state — works, sources,
shelves, bookmarks, reading progress and settings — and the content store (`Default-content/content.sqlite`) with downloaded novels (book and chapter
records, chapter text and images as blobs), the catalog mirror, the update ledger and the search index.

## Decision: only the main store syncs

The app launches sync with `SyncedVault(primary: stores.main, schemaFloor: ReaderSchema.syncFloor)` and declares no route. The content store stays on
each device, which is what the welcome promises: "Each device downloads the novels it needs". A novel is on a device exactly when its book record is
live in that device's content store (`ContentStorePresence`).

A route for the content store was looked at first (the spike). Its records are all `.general`, so iCloud would admit them, and CloudKit splits blobs
larger than its inline limit into parts. It was not taken, because with today's ShadowSync:

1. Blobs arrive only on demand (`SyncRuntime.fetchBlob`), and the shell offers no `fetchBlob` for a routed store (`SyncRuntimes`' routed runtimes are
   internal). A second device would receive every book and chapter record and so count the novel as downloaded, then fail to read its chapters.
2. Remove Download (`ContentRemoval.removeDownload`) writes record removals, which would sync and remove the novel from every device. There is no
   per-device way to drop a blob's local file while keeping its records.
3. A vault that declares routes can neither move nor follow a move (`routedStoresUnsupported`), so declaring one would take Move Library away.

The catalog mirror, update ledger and search index are `rd_local_*` tables, which never sync whichever way the store goes, so they weigh neither way.

## What a content route would need

Syncing downloads later takes these, in ShadowKit first and then in Reader:

1. A public `fetchBlob` for a routed store, through `SyncRuntimes` (today only the primary runtime's is reachable), so a device that received a
   chapter record can fetch its text.
2. A per-device blob release that keeps the records: dropping this device's copy of a chapter's file without writing a removal, so Remove Download
   frees space here and leaves the novel on the owner's other devices. `ContentRelease.releaseUnused` cannot be that: it frees only blobs nothing
   names, and only in a store that has never joined sync.
3. Presence defined as "the blob is on this device" rather than "the book record is live" (`ContentStorePresence`, `ContentPresence`), so a
   synced record without its file reads as not downloaded and the library offers to fetch it.
4. A way to start sync detached: today launching sync is what attaches iCloud on a first start, which is why "This Device Only" is held by not
   launching it at all (below). A library with a route would need its main store to stay detached while the route is set up, and routes to move
   with the vault, since a vault that declares one can neither move nor follow a move.

In Reader the route would be a `SyncStoreRoute` named in `SyncedVault.declaredRoutes` (its name is then stored layout and never changes), the
welcome's and Storage's copy about downloads staying per device would change, and `ContentRemoval.removeDownload` would split into "remove from
this device" (the release above) and "remove everywhere" (today's record removal).

Two consequences of the choice:

- A work's cover thumbnail (`WorkRecord.coverThumb`) is a main-store blob and does sync. A device that lacks it fetches it on demand through the
  primary runtime's `fetchBlob` (`ContentCoverImages.fetchThumbnail`).
- The content store never joins sync, so no sync collector frees its files. Remove Download frees disk only through `ContentRelease.releaseUnused`
  (`DownloadRemover.releaseUnused`), which Library's Remove from Library and Storage run after removing downloads.

## What syncs

The main store's records: works (title, author, kind, publication status, revision, chapter counts, tags, the cover thumbnail as a blob, the source link,
followed), reading progress (one row per novel and device: the place as chapter id, fraction, paragraph index and paragraph hash, the furthest
place, and the device as a random id and its kind, never the name its owner gave it), statuses and ratings,
shelves, bookmarks and their notes, sources (name and address only; a catalog's token or keys never), and the library's settings (`ReaderSettingsRecord`):
the app theme, the reading defaults and the update settings (daily check, Wi-Fi only, notify about new chapters, download automatically and its
size limit). The update settings therefore follow the library to every device; whether they should be per device (a phone on cellular and a Mac on
Wi-Fi may want different answers) is an open question for the owner, and changing it means moving them to device defaults.

## Removals from other devices

`removed` is a last-writer-wins register, and sync applies a remote change one segment at a time, so a novel can read as removed for a moment and
then be restored; and a download on this device may not be one any catalog can supply again. So nothing removes a download because a removal
arrived: Remove from Library removes the download on the device it is chosen on, and on every other device the removed work keeps its downloaded
text until the owner removes it in Storage, which lists it as no longer in the library.

`LibrarySweeper` cleans up only what can be rebuilt or has no restore path. A removed source takes its catalog mirror, update ledger and (on each
device, from that device's keychain) its token or keys; a source the library no longer names takes its mirror and ledger, the live ids read again right
before forgetting so a source added meanwhile keeps its first refresh. A removed novel with nothing on this device loses its update ledger rows,
reading appearance and cached cover, once per removal.

## Where the library lives

The welcome's answer is this device's alone (`LibraryLocationStore`, `com.shadow.apps.reader.library.location` in the app's defaults suite):

- **iCloud** (stored as `synced`): the app launches sync for the main store, and the shell decides where it attaches (iCloud on a first start in a
  build with CloudKit).
- **This Device Only**: the app never launches sync, so nothing is attached and the library is copied nowhere (catalog requests still go to the
  catalogs the owner added, as on any library). Settings › Sync says sync is off and, wherever sync
  can run in this process (not inert), offers Turn On Sync, which records `synced` and launches sync; the shell's Sync settings then take over, and
  whether iCloud attaches automatically stays the shell's business.

The shell has no "start detached" mode: launching sync is what attaches iCloud, so "This Device Only" is held by not launching it. Turning sync off
after it was on goes through the shell's Sync settings (detach), which keeps the choice off for good.

iCloud is offered only by a build whose `ShadowCapabilities` include CloudKit, and never under a UI test or while XCTest hosts the app.

## What stays per device

Catalog tokens and S3 keys with their region and the address they were saved for (keychain, this device only), resumable downloads (`Default-Work/Downloads`), the cover cache, the reader's appearance and each
novel's own, whether to offer another device's place, library sort and layout, recent searches, the device id that names reading progress rows (`com.shadow.apps.reader.device.id`), and the location choice.

Downloads run in the foreground only: there is no background `URLSession` transport yet, so on iOS a download pauses when the app leaves the
foreground and resumes where it stopped (an HTTP `Range` request) when it comes back.
