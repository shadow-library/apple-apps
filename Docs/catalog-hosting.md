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
<any folder>/novel.json       { "id", "title", "author"?, "description"?, "genres"?, "tags"?, "language"?, "status"?, "kind"?, "plannedChapters"?, "cover"?, "images"?, "gallery"? }
<any folder>/chapters/*.md    ordered by file name, numbers read numerically (2-b before 10-j)
<any folder>/<image files>    named by "cover" and "images": [{ "file", "role": "cover|character|scene|reference", "chapter"?, "caption"?, "id"? }]
```

`genres` holds the few shelves a novel belongs on, up to 16, from a fixed list: Action, Adventure, Comedy, Drama, Eastern Fantasy, Fantasy, Historical, Horror, Mystery, Psychological, Romance, Sci-fi, Slice of Life, Sports, Supernatural, Tragedy. Any other genre stops the publish, and Reader ignores one it does not know. `Wuxia`, `Xianxia` and `Xuanhuan` are published as `Eastern Fantasy`, and `Science Fiction` as `Sci-fi`. A genre says what kind of story it is; a rating (`Mature`), a relationship (`Harem`, `Yuri`) or a setting (`School Life`) is a tag. A novel without `genres` keeps its revision.

`tags` holds everything finer. [`Scripts/catalog/tags.json`](../Scripts/catalog/tags.json) lists the known ones, each with the other names that mean the same; the script publishes the listed name in its spelling (`nobles` becomes `Aristocracy`) and warns. A tag that is not listed is published as written, with a warning in case it is a typing mistake; add it to the file to make it a known one.

A chapter may open with front matter holding `id`, `title` and `number` (one `key: value` per line; a value starting with `"` is JSON). Without `id` the file name is used with its leading digits removed, so renumbering files does not change the chapter's identity. Without `title` the first `# Heading` is used. Without `number` the chapter's position is used. Ids are what readers diff on: set `id` explicitly for anything you might rename.

Chapters are Markdown with the blocks described in [novel-format.md](novel-format.md): tables, titled panels, footnotes and the rest. A chapter places an image with `![caption](images/gale.png)`, the path being the image's `file` in `novel.json`; the manifest then carries that path as the image's `file`, which is how Reader finds it. An image no chapter names is published without its path.

`gallery` lists the characters, places and things the novel has pictures of, in the order Reader shows them:

```json
"gallery": [
  { "kind": "location", "name": "The Harbor", "description": "Deep water on the lee side.", "firstChapter": "lk-arrival", "images": ["harbor-chart"] }
]
```

`kind` is `character`, `location`, `item`, `faction`, `creature`, `power` or `concept`; `images` holds image ids (the file name without its extension unless `id` says otherwise), and one image may serve several entries; `firstChapter` is a chapter id, and Reader holds the entry back until the reader has reached that chapter. A character may also have a `role`, `male lead`, `female lead` or `side`, which Reader shows with the name; Reader shows no other role. The description is shown as it stands, so keep secrets out of it. `caption`, `file`, `gallery`, `role` and `genres` are additions to contract v1: older readers ignore them.

A published `novel.json` may also name a wiki, `"wiki": { "path", "bytes", "sha256" }`, another addition to contract v1. The scripts here write none, and the checker verifies the file. It holds what a reader may look up, every value with the number of the chapter that reveals it:

```json
{ "format": 1, "entries": [
  { "id": "keeper", "kind": "character", "name": "The Keeper", "names": [{ "from": 3, "is": "Mara" }], "about": [{ "from": 1, "is": "She keeps the lamp." }],
    "facts": [{ "name": "Age", "values": [{ "from": 1, "is": "22" }, { "from": 3, "is": "23" }] }], "images": [{ "sha256": "<of a listed image>", "from": 1 }] }
] }
```

A value shows once its chapter is finished, the first chapter's from the start; the newest one shown replaces those before it, and one without `is` takes the fact away. An entry stays hidden until its first `about`. The novel's revision has to change with its wiki, and a novel with a wiki is downloaded file by file even when it offers a bundle.

Ids (novel and chapter) are restricted to `A-Z a-z 0-9 . _ ~ -`, start with a letter or digit, are at most 128 bytes, and a UUID suffix must be lower case. The script fails on any id that would otherwise change; it never rewrites one. Text fields (title, author, description, genres, tags) are cleaned of control, zero-width and bidirectional characters and composed to NFC, and the script prints a warning for each field it changed. A title over 1,024 bytes or a description over 20,000 fails rather than being cut.

## Publishing

```
mise run catalog:publish -- --source ./source --out ./site
mise run catalog:check -- ./site
```

Publish into the same `--out` every time. The script reads the tree already there, so it can carry the change history forward and keep unchanged files untouched. Upload with something that sends only changed files (`rsync`, `aws s3 sync`, `rclone sync`, `git push`). Because every file except `updates.json` and `index.json` is content-named and new content never overwrites old, the upload order is safe as long as `index.json` goes last: chapter and image files, manifests, shards, `updates.json`, `index.json`. A reader holding the old index keeps working against the old files until the new index lands, and an interrupted upload can simply be repeated. The publisher itself is crash-safe in the same way: it writes in that order, fsyncs each file before renaming it into place, removes leftover `*.partial` files on the next run, and rereads whatever history it can from a half-published tree (unreadable shards or feed entries are skipped with a warning; only an unparseable `index.json` stops it).

Options: `--now <instant>` fixes the clock (for tests), `--prune` deletes every file under `novels/` that the new tree does not reference (superseded manifests, chapter and image files no manifest names, folders of removed novels) and nothing outside `novels/` and `shards/`. Without it those files stay, so a reader mid-update never meets a 404. Superseded shards are always deleted once the new index is written, `--shard-size <n>` (default 500, at most 5,000), `--zip-threshold <bytes>` (default 262,144: a larger shard is served as `.json.zip` holding one `.json`).

`mise run catalog:check -- <dir> [--previous <earlier dir>] [--strict]` validates a tree against contract v1 and exits 1 listing every violation. With `--previous` it also checks that the history moved forward only. `--strict` additionally holds the feed to the 500 changes the publisher keeps (readers accept up to 2,000). The publisher runs the same check, strictly, on its tree before writing and again on the output directory afterwards. Run it on the host's copy after an upload to catch a half-finished sync.

## Republish semantics

- A novel's revision is a hash of its metadata, its chapter and image hashes, its captions and its gallery. The same source gives the same revision, so republishing an unchanged source writes nothing and adds no change.
- A new, revised, removed or renamed chapter, a metadata edit (description, genres, status, tags, title) and a changed image each give the novel a new revision and one entry in `updates.json`, stamped with the publish time.
- `at` only moves forward: a clock behind the previous publish is lifted to one second after the newest instant already published. `updates.json` keeps exactly the newest 500 changes; older ones fall off. A reader whose last check is older than the oldest kept change falls back to fetching the manifests of the novels it follows.
- A publish that changes nothing writes nothing, even when the zip library of a newer tool would compress a shard differently: an existing zip whose unzipped JSON is identical is kept byte for byte.
- Removing a novel from the source removes it from the shards. Readers that hold it keep their copy.
- A chapter removed from a manifest stays on the reader's device, marked as no longer in the source.
- Shards are split by sorted novel id, so adding a novel can move later novels into the next shard and rewrite those shards; the sample is small, so this only costs bandwidth on very large catalogs.

## Required server behavior

- Serve the files exactly as published: no `Content-Encoding`. Readers send `Accept-Encoding: identity`, and the index lists the size and SHA-256 of each file as served, so a host that recompresses or rewrites bodies breaks verification. Turn off minifiers and "auto optimize" features for the catalog.
- Send a validator (`ETag` or `Last-Modified`). Readers check `index.json` and `updates.json` with `If-None-Match` / `If-Modified-Since` and expect `304`. GitHub Pages, Cloudflare R2 and S3 all do.
- HTTPS only (plain `http` is accepted only for a loopback host: `localhost`, `127.0.0.1`, `::1`). Redirects (301, 302, 303, 307, 308) are followed only
  within the catalog's own origin and directory (on GitHub, also the same branch), at most 5; a redirect anywhere else fails the request before anything
  is sent there.
- CORS is not needed: Reader is a native app, not a web page.
- Range requests (`206`) let large downloads resume, with `If-Range` carrying a strong `ETag` or the `Last-Modified` date; hosts that support them
  need no setup, and a host that answers `200` simply restarts the file.
- Any `Content-Type` is fine.
- What a reader sends is only the path, `User-Agent: novel-catalog`, `Accept-Language: en`, `Accept-Encoding: identity`, the conditional headers
  above and, for a private catalog, its token or an S3 signature (the access key id, the time, the region and a hash; never the secret key). To GitHub
  it also sends the branch and two fixed headers, `Accept: application/vnd.github.raw+json` and `X-GitHub-Api-Version: 2026-03-10`. No app
  name or version, no device details, no cookies, and never the reader's progress or bookmarks. The host still sees each request's address, which
  files it asks for and whose token or key it carries.

## Free hosting

- GitHub Pages: commit the output folder (or publish it from a workflow) to a repository with Pages enabled.
- Cloudflare R2: put the output in a bucket and serve it through a custom domain or the public bucket URL.
- Any static host: Netlify, Vercel, S3 plus CloudFront, a home server behind Caddy or nginx. Add the catalog's URL in Reader under Sources.

## Private catalogs

Reader opens a private catalog in one of three ways, chosen in Add Catalog: a **web address** with an access token, **S3 storage** with an access key, or a **GitHub** repository with a token. Any of these credentials is kept in the device's keychain, goes only to the catalog's own origin and never syncs: a catalog synced to another device is listed there, and asks for its token or keys again under Settings › Sources. For S3 storage the address says which bucket and folder to read, so only the keys are asked for, plus the region for a provider chosen as Other. For GitHub it says the repository, branch and folder, so only the token is.

A token or key is used only for the exact address it was saved for, which is kept beside it in the keychain. Reader never edits a catalog's address, but the address syncs, so if another one arrives for a catalog you already have (another host, bucket, repository, branch or folder), Reader sends nothing there: Settings › Sources says that what is saved is for another address, shows the new one, and lets you enter the token or keys again or remove them. The catalog's page always shows its whole address. For Amazon S3, Cloudflare R2 and Google Cloud it also names the provider, bucket and folder, and for GitHub the repository, branch and folder; for other S3 storage it shows the server instead, since its address does not say which part is the bucket. If the address changes back, the saved ones work again. A token saved by a version of Reader before this one has no address beside it and is taken to belong to the address the catalog has when it is next used; Reader cannot tell whether that address had already changed by then.

### With a token

Reader sends `Authorization: Bearer <token>`. Static hosts have no tokens, so put a small check in front of the files:

- Cloudflare: a Worker bound to the R2 bucket that compares the `Authorization` header with a secret and returns `401` otherwise, then streams the object with its `ETag` and honors `If-None-Match`.
- Reverse proxy: nginx or Caddy in front of the folder with a rule that requires the header (`if ($http_authorization != "Bearer <token>") { return 401; }`) over HTTPS.

Keep the token out of the catalog and of the URL. Rotate it by changing the check and updating the token in Reader.

### With S3 keys

Reader signs each `GET` (AWS Signature Version 4) and needs no server in front of the bucket. Keep the bucket private, and make a key for Reader alone:

- **Never give Reader an administrator's, account-wide or root key.** A key that can only read this one catalog is enough: Reader never writes, deletes or lists.
- Upload with a different key, one that can write, and keep that one off the reading devices.
- Allow **read and list**. Reader does not list, but without that permission S3 answers `403` rather than `404` for a file that is missing. Reader cannot tell that from a refused key, so it holds back the catalog's update checks instead of noticing that a novel is gone.
- Requests are signed with the device's clock, which must be within 15 minutes of the provider's.

To rotate a key, make the new one, save it in Reader under Settings › Sources on every device, then delete the old one.

Bucket names are 3 to 63 lowercase letters, digits, dots and hyphens; Google also allows underscores, which Reader refuses. The folder may use only letters, digits, `.`, `_` and `-`, separated by `/`.

#### Amazon S3

Choose **Amazon S3** and enter the region, the bucket and, if the catalog is not at the bucket's root, its folder. Create an IAM user with no console access, attach this policy (here for the bucket `my-novels` and the folder `reader`) and make an access key for it:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    { "Effect": "Allow", "Action": "s3:GetObject", "Resource": "arn:aws:s3:::my-novels/reader/*" },
    { "Effect": "Allow", "Action": "s3:ListBucket", "Resource": "arn:aws:s3:::my-novels" }
  ]
}
```

The `arn:aws` prefix is the standard one: write `arn:aws-us-gov` for GovCloud, `arn:aws-cn` for AWS China and `arn:aws-eusc` for the AWS European Sovereign Cloud.

Reading is limited to the folder; listing is not, so the key can see the names of everything in the bucket. Do not narrow `s3:ListBucket` with an `s3:prefix` condition: a `GET` carries no prefix for the condition to match, so a missing file is expected to answer `403` again (this follows from how IAM evaluates conditions and has not been tried against a live bucket). If the names matter, give the catalog its own bucket. A bucket encrypted with your own KMS key also needs `kms:Decrypt` on that key.

AWS China and the AWS European Sovereign Cloud serve buckets under other host names: choose **Other** and enter their endpoint, such as `https://s3.cn-north-1.amazonaws.com.cn`, and region.

#### Cloudflare R2

Choose **Cloudflare R2** and enter the account ID, the bucket and the folder. On the R2 overview page, choose Manage beside API Tokens and create a token with **Object Read only**, applied to this bucket only; it covers reading and listing. Its access key ID has 32 characters and its secret is shown once. The token's own value is not used. A token is limited to buckets, not to folders, so give the catalog its own bucket if the rest is private.

If the bucket was created in a jurisdiction (EU, US or FedRAMP), choose the same one; it is served at a different address.

#### Google Cloud Storage and Firebase

Choose **Google Cloud or Firebase** and enter the bucket and the folder. Create a service account with no project roles, grant it **Storage Object Viewer** on the bucket (not on the project), then make an HMAC key for it in Cloud Storage › Settings › Interoperability. The role covers reading and listing, for the whole bucket.

A Firebase bucket (`<project>.firebasestorage.app` or `<project>.appspot.com`) is a Cloud Storage bucket and works the same way. IAM decides what the key can read, not Firebase's security rules, so a key for the default bucket can also read whatever the app's users uploaded there: make another bucket for the catalog.

#### Other S3-compatible storage

Choose **Other** and enter the endpoint (the service's address, without the bucket), the region its documentation gives and the addressing: path-style puts the bucket in the path, virtual-hosted in the host name. Use a key limited to reading and listing that bucket.

#### Uploading

Upload the two changing files last, `index.json` after everything else, so a reader never meets an index that names files not there yet:

```
aws s3 sync ./site s3://my-novels/reader --exclude index.json --exclude updates.json
aws s3 cp ./site/updates.json s3://my-novels/reader/updates.json
aws s3 cp ./site/index.json s3://my-novels/reader/index.json
```

For R2 add `--endpoint-url https://<account>.r2.cloudflarestorage.com`, or for a bucket created in a jurisdiction `https://<account>.eu.r2.cloudflarestorage.com` (`.us`, `.fedramp`). For Google use `gcloud storage rsync --recursive --exclude='^(index|updates)\.json$' ./site gs://my-novels/reader`, then `gcloud storage cp` for the two files. Do not compress on upload (`--gzip-local`, `--content-encoding`): the sizes and hashes are checked against the files as published.

### In a GitHub repository

Reader reads the files through GitHub's API (`api.github.com`), so a private repository needs no server. Only github.com works, not GitHub Enterprise Server or an enterprise on its own ghe.com address. Every request needs a token, even for a public repository: serve a public catalog from GitHub Pages instead.

Choose **GitHub** and enter the owner, the repository, the branch and, if the catalog is not at the repository's root, its folder, which may use only letters, digits, `.`, `_`, `~` and `-`, separated by `/`. Or paste the address of the repository, or of a folder in it, from github.com under Owner or Repository, and the fields fill in. If the branch has a slash in its name, check the Branch and Folder fields after pasting: the address does not say where the one ends and the other begins.

#### The token

On GitHub, open Settings › Developer settings › Personal access tokens › Fine-grained tokens and generate a token for Reader alone:

- **Resource owner:** the user or organization that owns the repository. An organization may have to approve the token before it works.
- **Expiration:** set one, and note it. When it passes, Reader says that GitHub doesn't accept the token; nothing you downloaded is lost.
- **Repository access:** Only select repositories, and only this one.
- **Permissions:** Repository permissions › Contents: **Read-only**. GitHub adds Metadata by itself; nothing else is needed.

Never give Reader a token that can write, or one that covers other repositories. A fine-grained token cannot read a repository you only collaborate on; that takes a classic token, whose `repo` scope can read and write every repository you can, so ask the owner to publish the catalog another way. To rotate a token, generate the new one, save it in Reader under Settings › Sources on every device, then delete the old one.

GitHub answers a repository the token cannot see as if it did not exist. Reader therefore names the repository, branch, folder and token together when the index is not there, and never takes it to mean that the novels are gone. When only a novel's own file is missing during a check for updates, it asks for the index again, and says the novel is no longer in the catalog only if the index is still there and unchanged.

#### Publishing

Keep the published tree in the repository, commit it and push:

```
git clone https://github.com/me/my-novels
echo '* -text' > my-novels/.gitattributes
mise run catalog:publish -- --source ./source --out ./my-novels/library
cd my-novels && git add -A && git commit -m 'Publish' && git push
```

A push moves the branch in one step, so the upload order does not matter. A refresh that is under way during a push may ask for a file the push removed and fail; the next one works. The `.gitattributes` line keeps git from changing line endings, which would break the sizes and hashes. Do not use Git LFS for the catalog's files: the repository then holds pointers, not the files. Do not keep the source folder's private notes in the same repository: the token can read all of it.

If the repository is renamed or transferred, Reader does not follow it to its new address and says so. Add the catalog again under the new one, then remove the old one.

#### What a large catalog costs

- **Requests.** GitHub allows 5,000 an hour for your account, shared with your other tokens and apps. Reader spends one for each chapter and image it downloads and two for each cover it shows for the first time, and spaces them out to stay below GitHub's 900 a minute. Checking an unchanged catalog spends none of them, since a `304` is not counted. A first download of a few thousand chapters can use the hour up: Reader stops asking, says the catalog is not available right now, and goes on from where it stopped when you try again after the hour.
- **File size.** GitHub's API serves files up to 100 MB, and a push with a file over 100 MiB is refused. Chapters, images and shards are all far below that; Reader refuses a larger bundle without asking for it.
- **Repository size.** Git keeps every version of every file ever pushed, so the repository only grows, and `--prune` frees nothing in its history. GitHub recommends staying under 1 GB, strongly recommends staying under 5 GB, and refuses a push over 2 GB. It also recommends at most 3,000 files in one folder, which a novel with more chapters than that passes. For a catalog that large, or one with many images that change, use S3 storage.

## Checking a real host

Two groups of tests stand behind the claim that a reader asks for only what changed.

- **Over a recording transport** (`UpdateChangesOnlyProofTests`, in `mise run test:packages`): for a public catalog, a Bearer token, S3 keys (generic, Cloudflare R2 at its path-style address with region `auto`, R2 in the `eu` jurisdiction, and Amazon virtual-hosted) and a GitHub token, the real update engine runs against a fake host and the exact list of requests is asserted. A catalog that has not changed costs `index.json` and `updates.json`, each with `If-None-Match`, each answered `304`. One new chapter in one of three followed novels costs the index, that novel's shard, the feed, that novel's manifest and that one chapter, and no other shard, manifest, chapter or image. A download that stopped part-way resumes with `Range` and `If-Range` from where it stopped, and when a host ignores `Range` only that file starts again. Every request goes to the catalog's own host with that kind's credential; an S3 signature is recomputed with CryptoKit alone, so it is not checked by the code that made it.
- **Against your own host** (`CatalogLiveTests`, opt-in): the same reads against a real R2 or other S3 bucket or a GitHub repository. It is skipped, with the reason, unless its variables are set, so a plain `swift test` or `mise run test:packages` never reaches a network.

The live suite reads the index, reads it again with its validator and expects `304`, reads the updates feed the same way, then one shard, one manifest and one chapter, whose size and SHA-256 are checked. It stops a download of the largest chapter of the first novel half-way and resumes it, and prints what the host did with `Range`. It then asks for a file that does not exist and expects not found, and reads the index with a key or token it makes up, expecting a refusal. The run fails if the second index or feed read is not `304`, if the missing file is not answered as not found, or if the made-up credential is served or refused in a way the suite does not know; on GitHub as on R2. What the host does with `Range` is only reported where a reader gets the file all the same: `206` (honoured), `200` (the file sent again from its start), `416` or a `206` that does not fit, after which the file is asked for again from its start. A `403`, a `501` or any `5xx` to that request fails the step `resume`. It only sends `GET` requests, to the one host the address names (for GitHub, `api.github.com`), writes nothing there and keeps nothing on the machine but a temporary folder it deletes. Before it builds a client it checks the address: for GitHub it must be a `https://github.com/<owner>/<repository>/tree/<branch>/<folder>/` address, and for other S3 an Amazon, Google or R2 address whose region matches (or a host you name in `SHADOW_CATALOG_LIVE_S3_HOST`); a wrong address fails the step `address` with nothing sent. Its failures name a step and an error code (with an HTTP status or a `URLError` number where there is one), never an address, bucket, account, owner, repository, key or token.

It needs a published catalog with at least one novel that has a chapter of two bytes or more, and a read-only credential of the kind described above, never an administrator's. For R2 and S3 the key must be allowed to list the bucket, or the missing file answers `403` and the suite reports `catalog.access_denied` instead of `catalog.not_found`.

| Variable | For | Holds |
| --- | --- | --- |
| `SHADOW_CATALOG_LIVE_R2_ACCOUNT` | Cloudflare R2 | the 32-character account id |
| `SHADOW_CATALOG_LIVE_R2_JURISDICTION` | R2, optional | `eu`, `us` or `fedramp`, if the bucket was created in one |
| `SHADOW_CATALOG_LIVE_R2_BUCKET` | R2 | the bucket |
| `SHADOW_CATALOG_LIVE_R2_FOLDER` | R2, optional | the folder of the catalog, if not the bucket's root |
| `SHADOW_CATALOG_LIVE_R2_ACCESS_KEY_ID` | R2 | the read-only token's access key id (32 characters) |
| `SHADOW_CATALOG_LIVE_R2_SECRET_ACCESS_KEY` | R2 | its secret access key |
| `SHADOW_CATALOG_LIVE_GITHUB_URL` | GitHub | `https://github.com/<owner>/<repository>/tree/<branch>/<folder>/` |
| `SHADOW_CATALOG_LIVE_GITHUB_TOKEN` | GitHub | the fine-grained, read-only token |
| `SHADOW_CATALOG_LIVE_S3_URL` | other S3 | the catalog's address as Reader saves it, with the folder and a closing `/`: `https://<bucket>.s3.<region>.amazonaws.com/<folder>/` (`https://s3.<region>.amazonaws.com/<bucket>/<folder>/` when the bucket name has dots) or `https://storage.googleapis.com/<bucket>/<folder>/` |
| `SHADOW_CATALOG_LIVE_S3_REGION` | other S3 | the region, or `auto` for Google |
| `SHADOW_CATALOG_LIVE_S3_ACCESS_KEY_ID` | other S3 | the access key id |
| `SHADOW_CATALOG_LIVE_S3_SECRET_ACCESS_KEY` | other S3 | the secret access key |
| `SHADOW_CATALOG_LIVE_S3_SESSION_TOKEN` | other S3, optional | a session token, for temporary keys |
| `SHADOW_CATALOG_LIVE_S3_HOST` | other S3, optional | the host name of an address that is not Amazon's, Google's or R2's, to confirm the keys may go there |

You can set one group or several. A group whose required variables are not all set is skipped, and setting one never needs another. A line saying `skipped` means that nothing was checked; the run passes without it.

### From nothing to a test catalog on R2

The sample `Packages/ReaderKit/Fixtures/catalog/site-v1` is a valid catalog (`mise run catalog:check -- Packages/ReaderKit/Fixtures/catalog/site-v1` passes). Run the commands from the root of this repository unless a step says otherwise.

1. In the Cloudflare dashboard, create a bucket (R2 › Create bucket) and leave its public access off (no public development URL, no custom domain). Note the bucket name and your account id (shown on the R2 overview page), and the jurisdiction if you chose one.
2. Create an API token for uploading: R2 › Manage API tokens › Create, with **Object Read & Write** on this bucket only. Keep it apart from the read-only one you make in step 5, and do not give it to Reader.
3. Give the AWS command line that token without typing it into your history. `aws configure` prompts for each value (and hides nothing, so do it where nobody can see the screen); give it the token's access key id and secret, region `auto`:

   ```
   aws configure --profile r2-write
   ```

4. Upload the sample, the index last (the endpoint is `https://<account>.r2.cloudflarestorage.com`, or `https://<account>.eu.r2.cloudflarestorage.com` for the `eu` jurisdiction):

   ```
   aws s3 sync Packages/ReaderKit/Fixtures/catalog/site-v1 s3://<bucket>/reader --exclude index.json --exclude updates.json --endpoint-url https://<account>.r2.cloudflarestorage.com --profile r2-write
   aws s3 cp Packages/ReaderKit/Fixtures/catalog/site-v1/updates.json s3://<bucket>/reader/updates.json --endpoint-url https://<account>.r2.cloudflarestorage.com --profile r2-write
   aws s3 cp Packages/ReaderKit/Fixtures/catalog/site-v1/index.json s3://<bucket>/reader/index.json --endpoint-url https://<account>.r2.cloudflarestorage.com --profile r2-write
   ```

5. Make the read-only token as described under Cloudflare R2 above: **Object Read only**, this bucket only. Copy its access key id and secret (the secret is shown once).
6. Create the file for the variables, readable by you only, and open it:

   ```
   (umask 077; touch .env.catalog-live)
   nano .env.catalog-live
   ```

   Put one line per variable, each value in single quotes, and save. The file is ignored by git (`.env.*` is in `.gitignore`).

   ```
   SHADOW_CATALOG_LIVE_R2_ACCOUNT='<account id>'
   SHADOW_CATALOG_LIVE_R2_BUCKET='<bucket>'
   SHADOW_CATALOG_LIVE_R2_FOLDER='reader'
   SHADOW_CATALOG_LIVE_R2_ACCESS_KEY_ID='<read-only key id>'
   SHADOW_CATALOG_LIVE_R2_SECRET_ACCESS_KEY='<read-only secret>'
   ```

   Add `SHADOW_CATALOG_LIVE_R2_JURISDICTION='eu'` (or `us`, `fedramp`) if the bucket has one.
7. Run it in a subshell, so nothing stays exported afterwards:

   ```
   (set -a; . ./.env.catalog-live; set +a; swift test --package-path Packages/ReaderKit --filter CatalogLive)
   ```

8. Read the output. The lines that start with `catalog-live[r2]:` are the answer: the status of the second index and feed read (`304` expected), whether `Range` was honoured, the status and code of the missing file and of the made-up keys (a made-up key of 20 characters and an unknown one of 32, whose answers have not been seen on a real R2). The run passes when the last line says `Test run with ... passed` and no `✘` is shown. If it fails, the failing line names the step and an error code; `catalog.access_denied` for the missing file means the token cannot list the bucket.
9. Clean up. `aws configure` keeps the upload key in plain text in `~/.aws/credentials`, so once the sample is uploaded, delete the uploading token in the dashboard, then the `[r2-write]` section of `~/.aws/credentials` and the `[profile r2-write]` section of `~/.aws/config`. When you no longer need the test, delete the bucket, the read-only token and `.env.catalog-live`.

To type the secret instead of keeping it in the file, leave its line out of the file and read it first in the same subshell (zsh):

```
(set -a; . ./.env.catalog-live; read -rs "SHADOW_CATALOG_LIVE_R2_SECRET_ACCESS_KEY?Secret access key: "; echo; set +a; swift test --package-path Packages/ReaderKit --filter CatalogLive)
```

Never export these variables in a profile: `mise run test:packages` would then reach your host every time.

### From nothing to a test catalog on GitHub

You need the GitHub command line, signed in (`gh auth login`), and a terminal at the root of this repository.

1. Create a private repository and clone it outside this repository, so that a later `git add -A` here can never pick it up (the first line notes where the sample is, so run it at this repository's root):

   ```
   SAMPLE="$PWD/Packages/ReaderKit/Fixtures/catalog/site-v1"
   cd ~
   gh repo create catalog-live-test --private --clone
   cd catalog-live-test
   ```

2. Publish the sample into it. `* -text` keeps git from changing line endings, which would break the sizes and hashes:

   ```
   echo '* -text' > .gitattributes
   cp -R "$SAMPLE" library
   git add -A
   git commit -m 'Sample catalog'
   git branch -M main
   git push -u origin main
   ```

3. On github.com, make the token as described under In a GitHub repository above: fine-grained, **Only select repositories** with this one, **Contents: Read-only**. Copy it.
4. Back in this repository, create the file for the variables (it is ignored by git) and open it:

   ```
   cd <this repository>
   (umask 077; touch .env.catalog-live)
   nano .env.catalog-live
   ```

   Put these two lines, with your user name and the token in single quotes, and save:

   ```
   SHADOW_CATALOG_LIVE_GITHUB_URL='https://github.com/<you>/catalog-live-test/tree/main/library/'
   SHADOW_CATALOG_LIVE_GITHUB_TOKEN='<token>'
   ```

5. Run it in a subshell:

   ```
   (set -a; . ./.env.catalog-live; set +a; swift test --package-path Packages/ReaderKit --filter CatalogLive)
   ```

6. Read the output as for R2, from the lines that start with `catalog-live[github]:`. GitHub's own answers to a conditional read of the index and to `Range` on raw contents have not been seen: a `304` is required, `Range` is only reported unless it is refused outright. The run passes when the last line says `Test run with ... passed`.
7. Clean up. Nothing here has an uploading token: you pushed as yourself, with what `gh auth login` or git already keeps. When you no longer need the test, delete the repository (its Settings › Danger Zone), its clone in `~/catalog-live-test`, the read-only token and `.env.catalog-live`.

### What stays unverified

Neither suite has been run against a real host. Unverified until someone runs it: that R2, S3 or Google accept the signatures of a `Range` request and a conditional one, and answer `304` and `If-Range` as the fake host does; whether GitHub's contents API answers a conditional request with `304` (the run fails if it does not) and what it does with a `Range` request (only reported, unless it is refused outright); that each provider answers a missing file with not found and a made-up key with a refusal the suite accepts (`catalog.key_rejected`, `catalog.signature_rejected`, `catalog.access_denied` or `catalog.unauthorized` for R2 and S3; `catalog.token_rejected` for GitHub); and that the update engine, not only the client and downloader the suite uses, behaves the same over the real network. Public and Bearer-token catalogs have no live suite, and the suite reads only the first shard, novel and chapter.

## Search and filters

The host never searches: Reader copies the shards to the device and queries that copy, so search works the same on every host and offline, sends nothing, and is as fresh as the last refresh. Text matches parts of words in the title, author, genres, tags and description. Filters take genres and tags (a novel must have every one chosen), status, `kind`, chapter count, language and `updatedAt`; results sort by match, date, title, chapters or words. `words`, `status` and `updatedAt` are optional, and a novel without one is left out by its filter and sorted last.

## Limits

| What | Limit |
| --- | --- |
| `index.json` | 1 MiB, at most 1,000 shards |
| Total of all shard files | 64 MiB, at most 200,000 novels |
| One shard | 16 MiB served, 32 MiB unzipped, 5,000 novels |
| `updates.json` | 2 MiB, 2,000 changes read; the publisher keeps 500 |
| `novel.json` | 8 MiB, 20,000 chapters, 5,000 images, 5,000 images named by the gallery |
| One chapter | 16 MiB |
| One image | 32 MiB |
| A wiki | 1 MiB, 5,000 entries |
| Paths | `A-Z a-z 0-9 . _ ~ - /` only, 512 bytes, no empty, `.` or `..` segment |
| A bundle (`.shadownovel`) a manifest names | 2 GiB, 100 MB on GitHub |
| Text | title, author and chapter titles 1,024 bytes; description 20,000 bytes; at most 16 genres and 64 tags of 64 bytes each; revision 128 bytes of visible ASCII; language 35 bytes of `A-Z a-z 0-9 -` |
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
