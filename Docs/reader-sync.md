# Shadow Reader sync

Shadow Reader keeps two stores per library (`ReaderStores`): the main store (`Default/vault.sqlite`) with the library's state — works, sources,
shelves, bookmarks, reading progress and settings — and the content store (`Default-content/content.sqlite`) with downloaded novels (book and chapter
records, chapter text and images as blobs), the catalog mirror, the update ledger and the search index.

## Decision: only the main store syncs

The app launches sync with `SyncedVault(primary: stores.main, schemaFloor: ReaderSchema.syncFloor)` and declares no route. The content store stays on
each device, which is what the welcome promises: "each device downloads the novels it needs". A novel is on a device exactly when its book record is
live in that device's content store (`ContentStorePresence`).

A route for the content store was looked at first (the spike). Its records are all `.general`, so iCloud would admit them, and CloudKit splits blobs
larger than its inline limit into parts. It was not taken, because with today's ShadowSync:

1. Blobs arrive only on demand (`SyncRuntime.fetchBlob`), and the shell offers no `fetchBlob` for a routed store (`SyncRuntimes`' routed runtimes are
   internal). A second device would receive every book and chapter record and so count the novel as downloaded, then fail to read its chapters.
2. Remove Download (`ContentRemoval.removeDownload`) writes record removals, which would sync and remove the novel from every device. There is no
   per-device way to drop a blob's local file while keeping its records.
3. A vault that declares routes can neither move nor follow a move (`routedStoresUnsupported`), so declaring one would take Move Library away.

The catalog mirror, update ledger and search index are `rd_local_*` tables, which never sync whichever way the store goes, so they weigh neither way.

To sync downloads later, ShadowKit would need: a public `fetchBlob` for a routed store; a per-device blob release that keeps records; and presence
defined as "the blob is on this device".

Two consequences of the choice:

- A work's cover thumbnail (`WorkRecord.coverThumb`) is a main-store blob and does sync. A device that lacks it fetches it on demand through the
  primary runtime's `fetchBlob` (`ContentCoverImages.fetchThumbnail`).
- The content store never joins sync, so no sync collector frees its files. Remove Download frees disk only through `ContentRelease.releaseUnused`
  (`DownloadRemover.releaseUnused`), which Library's Remove from Library and Storage run after removing downloads.

## Removals from other devices

`removed` is a last-writer-wins register, and sync applies a remote change one segment at a time, so a novel can read as removed for a moment and
then be restored; and a download on this device may not be one any catalog can supply again. So nothing removes a download because a removal
arrived: Remove from Library removes the download on the device it is chosen on, and on every other device the removed work keeps its downloaded
text until the owner removes it in Storage, which lists it as no longer in the library.

`LibrarySweeper` cleans up only what can be rebuilt or has no restore path. A removed source takes its catalog mirror, update ledger and (on each
device, from that device's keychain) its token; a source the library no longer names takes its mirror and ledger, the live ids read again right
before forgetting so a source added meanwhile keeps its first refresh. A removed novel with nothing on this device loses its update ledger rows,
reading appearance and cached cover, once per removal.

## Where the library lives

The welcome's answer is this device's alone (`LibraryLocationStore`, `com.shadow.apps.reader.library.location` in the app's defaults suite):

- **iCloud** (stored as `synced`): the app launches sync for the main store, and the shell decides where it attaches (iCloud on a first start in a
  build with CloudKit).
- **This Device Only**: the app never launches sync, so nothing is attached and nothing leaves the device. Settings › Sync says sync is off and, wherever sync
  can run in this process (not inert), offers Turn On Sync, which records `synced` and launches sync; the shell's Sync settings then take over, and
  whether iCloud attaches automatically stays the shell's business.

The shell has no "start detached" mode: launching sync is what attaches iCloud, so "This Device Only" is held by not launching it. Turning sync off
after it was on goes through the shell's Sync settings (detach), which keeps the choice off for good.

iCloud is offered only by a build whose `ShadowCapabilities` include CloudKit, and never under a UI test or while XCTest hosts the app.

## What stays per device

Catalog tokens (keychain, this device only), resumable downloads (`Default-Work/Downloads`), the cover cache, reader appearance, library sort and
layout, recent searches, the device id that names reading progress rows (`com.shadow.apps.reader.device.id`), and the location choice.

Downloads run in the foreground only: there is no background `URLSession` transport yet, so on iOS a download pauses when the app leaves the
foreground and resumes where it stopped (an HTTP `Range` request) when it comes back.
