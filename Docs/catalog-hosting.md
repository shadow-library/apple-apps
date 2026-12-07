# Hosting a Shadow Reader catalog

A catalog is a folder of static files. Reader reads it with plain `GET` requests, so any static host serves it: there is no server to run, no database and no API key.

## What gets published

`Scripts/catalog/publish-catalog.ts` turns a source folder into the tree below. Nothing in it is dynamic.

```
index.json                                      catalog name, contact, updatedAt, count, shard list, updates path
updates.json                                    bare array, the newest 500 changes, newest first
shards/0000-<hash8>.json[.zip]                  bare array of novel entries (browse and search read only these)
novels/<id>/novel-<hash8>.json                  manifest: chapters, images, revision; the shard entry's `novel` names it
novels/<id>/chapters/<sha256>.md                immutable chapter text, named by its hash
novels/<id>/images/<sha256>.<png|jpg|gif|webp>  immutable images, covers included
```

Chapter and image paths are content addresses, and shards and manifests are named by a hash of their content (`<hash8>` is the first 8 hex characters of the SHA-256 of the unzipped JSON for a shard, of the file for a manifest). A file never changes after it is published, so it can be cached forever and a reader that holds an older manifest can still fetch what it names.

## Source layout

```
catalog.json                  { "name", "contact", "shardSize"?, "zipThreshold"? }
<any folder>/novel.json       { "id", "title", "author"?, "description"?, "tags"?, "language"?, "status"?, "kind"?, "plannedChapters"?, "cover"?, "images"? }
<any folder>/chapters/*.md    ordered by file name, numbers read numerically (2-b before 10-j)
<any folder>/<image files>    named by "cover" and "images": [{ "file", "role": "cover|character|scene", "chapter"?, "id"? }]
```

A chapter may open with front matter holding `id`, `title` and `number` (one `key: value` per line; a value starting with `"` is JSON). Without `id` the file name is used with its leading digits removed, so renumbering files does not change the chapter's identity. Without `title` the first `# Heading` is used. Without `number` the chapter's position is used. Ids are what readers diff on: set `id` explicitly for anything you might rename.

Ids (novel and chapter) are restricted to `A-Z a-z 0-9 . _ ~ -`, start with a letter or digit, are at most 128 bytes, and a UUID suffix must be lower case. The script fails on any id that would otherwise change; it never rewrites one. Text fields (title, author, description, tags) are cleaned of control, zero-width and bidirectional characters and composed to NFC, and the script prints a warning for each field it changed. A title over 1,024 bytes or a description over 20,000 fails rather than being cut.

## Publishing

```
mise run catalog:publish -- --source ./source --out ./site
mise run catalog:check -- ./site
```

Publish into the same `--out` every time. The script reads the tree already there, so it can carry the change history forward and keep unchanged files untouched. Upload with something that sends only changed files (`rsync`, `aws s3 sync`, `rclone sync`, `git push`). Because every file except `updates.json` and `index.json` is content-named and new content never overwrites old, the upload order is safe as long as `index.json` goes last: chapter and image files, manifests, shards, `updates.json`, `index.json`. A reader holding the old index keeps working against the old files until the new index lands, and an interrupted upload can simply be repeated. The publisher itself is crash-safe in the same way: it writes in that order, fsyncs each file before renaming it into place, removes leftover `*.partial` files on the next run, and rereads whatever history it can from a half-published tree (unreadable shards or feed entries are skipped with a warning; only an unparseable `index.json` stops it).

Options: `--now <instant>` fixes the clock (for tests), `--prune` deletes every file under `novels/` that the new tree does not reference (superseded manifests, chapter and image files no manifest names, folders of removed novels) and nothing outside `novels/` and `shards/`. Without it those files stay, so a reader mid-update never meets a 404. Superseded shards are always deleted once the new index is written, `--shard-size <n>` (default 500, at most 5,000), `--zip-threshold <bytes>` (default 262,144: a larger shard is served as `.json.zip` holding one `.json`).

`mise run catalog:check -- <dir> [--previous <earlier dir>] [--strict]` validates a tree against contract v1 and exits 1 listing every violation. With `--previous` it also checks that the history moved forward only. `--strict` additionally holds the feed to the 500 changes the publisher keeps (readers accept up to 2,000). The publisher runs the same check, strictly, on its tree before writing and again on the output directory afterwards. Run it on the host's copy after an upload to catch a half-finished sync.

## Republish semantics

- A novel's revision is a hash of its metadata and its chapter and image hashes. The same source gives the same revision, so republishing an unchanged source writes nothing and adds no change.
- A new, revised, removed or renamed chapter, a metadata edit (description, status, tags, title) and a changed image each give the novel a new revision and one entry in `updates.json`, stamped with the publish time.
- `at` only moves forward: a clock behind the previous publish is lifted to one second after the newest instant already published. `updates.json` keeps exactly the newest 500 changes; older ones fall off. A reader whose last check is older than the oldest kept change falls back to fetching the manifests of the novels it follows.
- A publish that changes nothing writes nothing, even when the zip library of a newer tool would compress a shard differently: an existing zip whose unzipped JSON is identical is kept byte for byte.
- Removing a novel from the source removes it from the shards. Readers that hold it keep their copy.
- A chapter removed from a manifest stays on the reader's device, marked as no longer in the source.
- Shards are split by sorted novel id, so adding a novel can move later novels into the next shard and rewrite those shards; the sample is small, so this only costs bandwidth on very large catalogs.

## Required server behavior

- Serve the files exactly as published: no `Content-Encoding`. Readers send `Accept-Encoding: identity`, and the index lists the size and SHA-256 of each file as served, so a host that recompresses or rewrites bodies breaks verification. Turn off minifiers and "auto optimize" features for the catalog.
- Send a validator (`ETag` or `Last-Modified`). Readers check `index.json` and `updates.json` with `If-None-Match` / `If-Modified-Since` and expect `304`. GitHub Pages, Cloudflare R2 and S3 all do.
- HTTPS only (plain `http` is accepted only for a loopback host: `localhost`, `127.0.0.1`, `::1`). Redirects (301, 302, 303, 307, 308) are followed only
  within the catalog's own origin and directory, at most 5; a redirect anywhere else fails the request before anything is sent there.
- CORS is not needed: Reader is a native app, not a web page.
- Range requests (`206`) let large downloads resume, with `If-Range` carrying a strong `ETag` or the `Last-Modified` date; hosts that support them
  need no setup, and a host that answers `200` simply restarts the file.
- Any `Content-Type` is fine.
- What a reader sends is only the path, `User-Agent: novel-catalog`, `Accept-Language: en`, `Accept-Encoding: identity`, the conditional headers
  above and, for a private catalog, its token: no app name or version, no device details, no cookies, and never the reader's progress or bookmarks.
  The host still sees each request's address and which files it asks for.

## Free hosting

- GitHub Pages: commit the output folder (or publish it from a workflow) to a repository with Pages enabled.
- Cloudflare R2: put the output in a bucket and serve it through a custom domain or the public bucket URL.
- Any static host: Netlify, Vercel, S3 plus CloudFront, a home server behind Caddy or nginx. Add the catalog's URL in Reader under Sources.

## Private catalogs

Reader can send `Authorization: Bearer <token>`, kept in the device keychain and never synced; the token goes only to the catalog's own origin. Static hosts have no tokens, so put a small check in front of the files:

- Cloudflare: a Worker bound to the R2 bucket that compares the `Authorization` header with a secret and returns `401` otherwise, then streams the object with its `ETag` and honors `If-None-Match`.
- Reverse proxy: nginx or Caddy in front of the folder with a rule that requires the header (`if ($http_authorization != "Bearer <token>") { return 401; }`) over HTTPS.

Keep the token out of the catalog and of the URL. Rotate it by changing the check and updating the token in Reader.

## Limits

| What | Limit |
| --- | --- |
| `index.json` | 1 MiB, at most 1,000 shards |
| Total of all shard files | 64 MiB, at most 200,000 novels |
| One shard | 16 MiB served, 32 MiB unzipped, 5,000 novels |
| `updates.json` | 2 MiB, 2,000 changes read; the publisher keeps 500 |
| `novel.json` | 8 MiB, 20,000 chapters, 5,000 images |
| One chapter | 16 MiB |
| One image | 32 MiB |
| Paths | `A-Z a-z 0-9 . _ ~ - /` only, 512 bytes, no empty, `.` or `..` segment |
| A bundle (`.shadownovel`) a manifest names | 2 GiB |
| Text | title, author and chapter titles 1,024 bytes; description 20,000 bytes; at most 64 tags of 64 bytes; revision 128 bytes of visible ASCII; language 35 bytes of `A-Z a-z 0-9 -` |
| Access token | 4,096 bytes of RFC 6750 `b64token` characters |

A file over its limit is refused, and a reader refuses a whole manifest with any bad chapter or a duplicate id. Beyond the contract, a library keeps
less than a catalog may serve (`ImportLimits`); an update past these is shown as too large and is not downloaded:

| What a library keeps | Limit |
| --- | --- |
| Chapters per novel | 20,000 |
| One chapter | 2 MiB of Markdown |
| Images per novel | 2,000, each at most 16 MiB |
| One download (all new and revised files) | 256 MiB on the Mac, 128 MiB on iPhone and iPad |
| Tags | 64, each cut to 100 characters |

Bundles (a whole novel as one `.shadownovel` file) are not produced by this script: a manifest may name one, but publishing writes none.

## Sample catalog

`Packages/ReaderKit/Fixtures/catalog/` holds a source folder per publish (`source/v1`, `source/v2`) and the trees they produce (`site-v1`, `site-v2`: a new chapter, a revised chapter, a removed chapter and a metadata-only change). `mise run catalog:fixtures` rewrites the sites and `mise run catalog:test` fails if the committed ones differ.
