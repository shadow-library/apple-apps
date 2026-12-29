import { createHash } from 'node:crypto';
import { existsSync, readFileSync, statSync } from 'node:fs';
import { join } from 'node:path';

import type { CatalogTree, ChangeFile, EntryFile, IndexFile, ManifestFile, ShardRef } from './catalog-types';
import { CATALOG_FORMAT, CATALOG_VERSION, LIMITS } from './catalog-limits';
import { byteLength, isCanonicalNovelId, isCatalogPath, isClean, isClientIdentifier, isDigest, isLanguageTag, isRevision, parseInstant } from './catalog-text';
import { GENRES, isGenre } from './vocabulary';
import { readZip } from './zip';

export interface FileSource {
  read(path: string): Promise<Buffer | undefined>;
}

export interface Violation {
  path: string;
  rule: string;
  message: string;
}

export interface CheckResult {
  violations: Violation[];
  tree?: CatalogTree;
  files: number;
}

type Json = Record<string, unknown>;

export function directorySource(root: string): FileSource {
  return {
    async read(path) {
      const location = join(root, path);
      if (!existsSync(location) || !statSync(location).isFile()) return undefined;
      return readFileSync(location);
    },
  };
}

export function memorySource(files: Map<string, Buffer>): FileSource {
  return { read: async (path) => files.get(path) };
}

const sha256 = (data: Uint8Array): string => createHash('sha256').update(data).digest('hex');
const isRecord = (value: unknown): value is Json => typeof value === 'object' && value !== null && !Array.isArray(value);

export async function checkCatalog(source: FileSource, options: { previous?: FileSource; strict?: boolean } = {}): Promise<CheckResult> {
  const violations: Violation[] = [];
  let files = 0;
  const fail = (path: string, rule: string, message: string): void => {
    violations.push({ path, rule, message });
  };

  const readJSON = async (path: string, maximumBytes: number): Promise<unknown> => {
    const data = await source.read(path);
    if (data === undefined) return void fail(path, 'file.missing', 'the file does not exist');
    files += 1;
    if (data.length > maximumBytes) return void fail(path, 'file.too_large', `the file is larger than ${maximumBytes} bytes`);
    try {
      return JSON.parse(data.toString('utf8'));
    } catch {
      return void fail(path, 'file.malformed', 'the file is not JSON');
    }
  };

  const integer = (path: string, member: string, value: unknown, maximum: number, required = true): value is number => {
    if (value === undefined && !required) return false;
    if (typeof value === 'number' && Number.isInteger(value) && value >= 0 && value <= maximum) return true;
    fail(path, 'member.invalid', `${member} must be an integer from 0 to ${maximum}`);
    return false;
  };

  const textMember = (path: string, member: string, value: unknown, options: { required?: boolean; multiline?: boolean; maximumBytes?: number } = {}): boolean => {
    if (value === undefined && !options.required) return false;
    const maximum = options.maximumBytes ?? LIMITS.textBytes;
    if (typeof value === 'string' && value !== '' && byteLength(value) <= maximum && isClean(value, options.multiline ?? false)) return true;
    fail(path, 'text.invalid', `${member} must be non-empty text of at most ${maximum} bytes without control, invisible or bidirectional characters or edge whitespace`);
    return false;
  };

  const pathMember = (path: string, member: string, value: unknown, required = true): value is string => {
    if (value === undefined && !required) return false;
    if (typeof value === 'string' && isCatalogPath(value)) return true;
    fail(path, 'path.unsafe', `${member} must be unreserved ASCII (A-Z a-z 0-9 . _ ~ - /), at most ${LIMITS.pathBytes} bytes, with no empty, . or .. segment`);
    return false;
  };

  const digestMember = (path: string, member: string, value: unknown): value is string => {
    if (typeof value === 'string' && isDigest(value)) return true;
    fail(path, 'member.invalid', `${member} must be 64 lowercase hexadecimal characters`);
    return false;
  };

  const instantMember = (path: string, member: string, value: unknown, required = true): number | undefined => {
    if (value === undefined && !required) return undefined;
    const millis = typeof value === 'string' ? parseInstant(value) : undefined;
    if (millis === undefined) fail(path, 'instant.invalid', `${member} must be an ISO 8601 UTC instant such as 2026-12-06T08:00:00Z`);
    return millis;
  };

  const rawMember = (path: string, member: string, value: unknown, maximumBytes: number, required = true): boolean => {
    if (value === undefined && !required) return true;
    if (typeof value === 'string' && value !== '' && byteLength(value) <= maximumBytes && isClean(value)) return true;
    fail(path, 'text.invalid', `${member} must be a non-empty value of at most ${maximumBytes} bytes without invisible characters`);
    return false;
  };

  const revisionMember = (path: string, value: unknown): value is string => {
    if (typeof value === 'string' && isRevision(value)) return true;
    fail(path, 'member.invalid', `revision must be 1 to ${LIMITS.revisionBytes} visible ASCII characters`);
    return false;
  };

  const rawIndex = await readJSON('index.json', LIMITS.indexBytes);
  if (rawIndex === undefined) return { violations, files };
  if (!isRecord(rawIndex)) {
    fail('index.json', 'file.malformed', 'the index is not a JSON object');
    return { violations, files };
  }
  const indexOK = violations.length;
  if (rawIndex.format !== CATALOG_FORMAT) fail('index.json', 'index.format', `format must be ${CATALOG_FORMAT}`);
  if (rawIndex.version !== CATALOG_VERSION) fail('index.json', 'index.version', `version must be ${CATALOG_VERSION}`);
  textMember('index.json', 'name', rawIndex.name, { required: true });
  textMember('index.json', 'contact', rawIndex.contact, { required: true });
  const updatedAt = instantMember('index.json', 'updatedAt', rawIndex.updatedAt);
  integer('index.json', 'count', rawIndex.count, LIMITS.catalogEntries);
  if (rawIndex.updates !== undefined) pathMember('index.json', 'updates', rawIndex.updates);
  if (!Array.isArray(rawIndex.shards)) {
    fail('index.json', 'index.shards', 'shards must be a list');
    return { violations, files };
  }
  if (rawIndex.shards.length > LIMITS.shards) fail('index.json', 'index.shards', `it lists more than ${LIMITS.shards} shards`);

  const shardRefs: ShardRef[] = [];
  const shardPaths = new Set<string>();
  for (const [position, shard] of rawIndex.shards.entries()) {
    const where = `index.json shards[${position}]`;
    if (!isRecord(shard)) {
      fail('index.json', 'index.shards', `${where} is not an object`);
      continue;
    }
    const valid =
      pathMember('index.json', `${where}.path`, shard.path) &&
      integer('index.json', `${where}.count`, shard.count, LIMITS.entriesPerShard) &&
      integer('index.json', `${where}.bytes`, shard.bytes, LIMITS.shardBytes) &&
      digestMember('index.json', `${where}.sha256`, shard.sha256);
    if (!valid) continue;
    if (shardPaths.has(shard.path as string)) fail('index.json', 'index.shards', `${shard.path} is listed twice`);
    shardPaths.add(shard.path as string);
    shardRefs.push(shard as unknown as ShardRef);
  }
  if (shardRefs.reduce((sum, shard) => sum + shard.bytes, 0) > LIMITS.catalogShardBytes) {
    fail('index.json', 'index.limits', `the shards add up to more than ${LIMITS.catalogShardBytes} bytes`);
  }
  if (typeof rawIndex.count === 'number' && shardRefs.reduce((sum, shard) => sum + shard.count, 0) !== rawIndex.count) {
    fail('index.json', 'index.count', 'count is not the sum of the shards counts');
  }
  const indexComplete = violations.length === indexOK;

  const entries: EntryFile[] = [];
  const seenAcrossShards = new Set<string>();
  for (const shard of shardRefs) {
    const data = await source.read(shard.path);
    if (data === undefined) {
      fail(shard.path, 'file.missing', 'the shard does not exist');
      continue;
    }
    files += 1;
    if (data.length !== shard.bytes) fail(shard.path, 'shard.bytes', `the file has ${data.length} bytes but the index says ${shard.bytes}`);
    if (sha256(data) !== shard.sha256) fail(shard.path, 'shard.sha256', 'the file does not match the index sha256');
    let json: Buffer = data;
    if (shard.path.toLowerCase().endsWith('.zip')) {
      try {
        const members = readZip(data, 4, LIMITS.shardJSONBytes).filter((member) => !member.isDirectory);
        if (members.length !== 1 || members[0].isSymbolicLink || !members[0].name.toLowerCase().endsWith('.json')) {
          fail(shard.path, 'shard.zip', 'a zipped shard holds exactly one .json file and nothing else');
          continue;
        }
        json = members[0].data;
      } catch (error) {
        fail(shard.path, 'shard.zip', `the zip cannot be read: ${error instanceof Error ? error.message : String(error)}`);
        continue;
      }
    }
    if (json.length > LIMITS.shardJSONBytes) {
      fail(shard.path, 'file.too_large', 'the JSON is larger than the limit');
      continue;
    }
    let list: unknown;
    try {
      list = JSON.parse(json.toString('utf8'));
    } catch {
      fail(shard.path, 'file.malformed', 'the shard is not JSON');
      continue;
    }
    if (!Array.isArray(list)) {
      fail(shard.path, 'shard.shape', 'a shard is a bare JSON array of entries');
      continue;
    }
    if (list.length > LIMITS.entriesPerShard) fail(shard.path, 'shard.limits', `it lists more than ${LIMITS.entriesPerShard} novels`);
    if (list.length !== shard.count) fail(shard.path, 'shard.count', `it lists ${list.length} novels but the index says ${shard.count}`);
    const inShard = new Set<string>();
    for (const [position, entry] of list.entries()) {
      const where = `${shard.path}[${position}]`;
      if (!isRecord(entry)) {
        fail(shard.path, 'entry.shape', `${where} is not an object`);
        continue;
      }
      const before = violations.length;
      if (typeof entry.id !== 'string' || !isCanonicalNovelId(entry.id)) fail(shard.path, 'entry.id', `${where}.id is not a canonical novel id`);
      revisionMember(shard.path, entry.revision);
      textMember(shard.path, `${where}.title`, entry.title, { required: true });
      textMember(shard.path, `${where}.author`, entry.author);
      textMember(shard.path, `${where}.description`, entry.description, { multiline: true, maximumBytes: LIMITS.descriptionBytes });
      for (const member of ['status', 'kind'] as const) if (entry[member] !== undefined) rawMember(shard.path, `${where}.${member}`, entry[member], LIMITS.vocabularyBytes);
      if (entry.language !== undefined && (typeof entry.language !== 'string' || !isLanguageTag(entry.language))) {
        fail(shard.path, 'entry.language', `${where}.language must be letters, digits and hyphens, at most ${LIMITS.languageBytes} bytes`);
      }
      for (const member of ['genres', 'tags'] as const) {
        const labels = entry[member];
        if (labels === undefined) continue;
        const isLabel = (label: unknown): boolean => typeof label === 'string' && label !== '' && byteLength(label) <= LIMITS.tagBytes && isClean(label);
        if (!Array.isArray(labels) || labels.length > LIMITS[member] || !labels.every(isLabel)) {
          fail(shard.path, `entry.${member}`, `${where}.${member} must be at most ${LIMITS[member]} clean, non-empty ${member} of at most ${LIMITS.tagBytes} bytes`);
        } else if (member === 'genres' && !labels.every(isGenre)) fail(shard.path, 'entry.genres', `${where}.genres must come from the fixed list: ${GENRES.join(', ')}`);
      }
      integer(shard.path, `${where}.chapters`, entry.chapters, LIMITS.chaptersPerNovel);
      integer(shard.path, `${where}.plannedChapters`, entry.plannedChapters, LIMITS.chaptersPerNovel, false);
      integer(shard.path, `${where}.words`, entry.words, LIMITS.wordsMaximum, false);
      instantMember(shard.path, `${where}.updatedAt`, entry.updatedAt, false);
      pathMember(shard.path, `${where}.cover`, entry.cover, false);
      pathMember(shard.path, `${where}.novel`, entry.novel);
      if (typeof entry.id !== 'string' || violations.length > before) continue;
      if (inShard.has(entry.id)) fail(shard.path, 'shard.duplicate', `${entry.id} is listed twice in this shard`);
      else if (seenAcrossShards.has(entry.id)) fail(shard.path, 'shard.duplicate', `${entry.id} is listed in another shard as well`);
      inShard.add(entry.id);
      seenAcrossShards.add(entry.id);
      entries.push(entry as unknown as EntryFile);
    }
  }

  for (const entry of entries) {
    const manifest = await checkManifest(entry);
    if (manifest === undefined) continue;
    for (const chapter of manifest.chapters) await checkFile(entry.novel, chapter.path, chapter.bytes, chapter.sha256, LIMITS.chapterBytes);
    for (const image of manifest.images) await checkFile(entry.novel, image.path, image.bytes, image.sha256, LIMITS.imageBytes);
    if (manifest.bundle) await checkFile(entry.novel, manifest.bundle.path, manifest.bundle.bytes, manifest.bundle.sha256, 2 ** 31);
    if (manifest.wiki) await checkWiki(entry.novel, manifest.wiki);
  }

  async function checkWiki(owner: string, wiki: NonNullable<ManifestFile['wiki']>): Promise<void> {
    await checkFile(owner, wiki.path, wiki.bytes, wiki.sha256, LIMITS.wikiBytes);
    const raw = await readJSON(wiki.path, LIMITS.wikiBytes);
    if (raw === undefined) return;
    if (!isRecord(raw) || raw.format !== 1 || !Array.isArray(raw.entries)) return fail(wiki.path, 'wiki.format', 'the wiki needs format 1 and a list of entries');
    if (raw.entries.length > LIMITS.wikiEntries) fail(wiki.path, 'wiki.limits', `it has more than ${LIMITS.wikiEntries} entries`);
  }

  async function checkFile(owner: string, path: string, bytes: number | undefined, digest: string, maximumBytes: number): Promise<void> {
    const data = await source.read(path);
    if (data === undefined) return fail(owner, 'file.missing', `${path} does not exist`);
    files += 1;
    if (data.length > maximumBytes) fail(owner, 'file.too_large', `${path} is larger than ${maximumBytes} bytes`);
    if (bytes !== undefined && data.length !== bytes) fail(owner, 'file.bytes', `${path} has ${data.length} bytes but the manifest says ${bytes}`);
    if (sha256(data) !== digest) fail(owner, 'file.sha256', `${path} does not match its sha256`);
  }

  async function checkManifest(entry: EntryFile): Promise<ManifestFile | undefined> {
    const before = violations.length;
    const raw = await readJSON(entry.novel, LIMITS.manifestBytes);
    if (raw === undefined) return undefined;
    if (!isRecord(raw)) return void fail(entry.novel, 'file.malformed', 'the manifest is not a JSON object');
    if (raw.id !== entry.id) fail(entry.novel, 'manifest.id', `the manifest id ${JSON.stringify(raw.id)} is not the requested ${entry.id}`);
    if (revisionMember(entry.novel, raw.revision) && raw.revision !== entry.revision) {
      fail(entry.novel, 'manifest.revision', `the manifest revision ${raw.revision} is not the shard's ${entry.revision}`);
    }
    if (raw.status !== undefined) rawMember(entry.novel, 'status', raw.status, LIMITS.vocabularyBytes);
    if (!Array.isArray(raw.chapters)) return void fail(entry.novel, 'manifest.chapters', 'chapters must be a list');
    if (raw.chapters.length > LIMITS.chaptersPerNovel) fail(entry.novel, 'manifest.limits', `it lists more than ${LIMITS.chaptersPerNovel} chapters`);
    if (raw.chapters.length !== entry.chapters) fail(entry.novel, 'manifest.chapters', `it lists ${raw.chapters.length} chapters but the shard says ${entry.chapters}`);
    const chapterIds = new Set<string>();
    for (const [position, chapter] of raw.chapters.entries()) {
      const where = `chapters[${position}]`;
      if (!isRecord(chapter)) {
        fail(entry.novel, 'manifest.chapters', `${where} is not an object`);
        continue;
      }
      if (typeof chapter.id !== 'string' || !isClientIdentifier(chapter.id)) fail(entry.novel, 'chapter.id', `${where}.id is not a chapter id`);
      else if (chapterIds.has(chapter.id)) fail(entry.novel, 'chapter.duplicate', `chapter id ${chapter.id} is listed twice`);
      else chapterIds.add(chapter.id);
      integer(entry.novel, `${where}.number`, chapter.number, LIMITS.chapterNumber);
      if (chapter.title !== undefined && (typeof chapter.title !== 'string' || byteLength(chapter.title) > LIMITS.textBytes || !isClean(chapter.title))) {
        fail(entry.novel, 'text.invalid', `${where}.title must be clean text of at most ${LIMITS.textBytes} bytes`);
      }
      integer(entry.novel, `${where}.words`, chapter.words, LIMITS.wordsMaximum, false);
      digestMember(entry.novel, `${where}.sha256`, chapter.sha256);
      integer(entry.novel, `${where}.bytes`, chapter.bytes, LIMITS.chapterBytes);
      pathMember(entry.novel, `${where}.path`, chapter.path);
    }
    const images = raw.images ?? [];
    if (!Array.isArray(images)) return void fail(entry.novel, 'manifest.images', 'images must be a list');
    if (images.length > LIMITS.imagesPerNovel) fail(entry.novel, 'manifest.limits', `it lists more than ${LIMITS.imagesPerNovel} images`);
    for (const [position, image] of images.entries()) {
      const where = `images[${position}]`;
      if (!isRecord(image)) {
        fail(entry.novel, 'manifest.images', `${where} is not an object`);
        continue;
      }
      rawMember(entry.novel, `${where}.id`, image.id, LIMITS.identifierBytes);
      rawMember(entry.novel, `${where}.role`, image.role, LIMITS.vocabularyBytes);
      if (image.chapter !== undefined && (typeof image.chapter !== 'string' || !chapterIds.has(image.chapter))) {
        fail(entry.novel, 'image.chapter', `${where}.chapter does not name a listed chapter`);
      }
      digestMember(entry.novel, `${where}.sha256`, image.sha256);
      integer(entry.novel, `${where}.bytes`, image.bytes, LIMITS.imageBytes, false);
      pathMember(entry.novel, `${where}.path`, image.path);
      rawMember(entry.novel, `${where}.file`, image.file, LIMITS.pathBytes, false);
      textMember(entry.novel, `${where}.caption`, image.caption);
    }
    checkGallery(entry.novel, raw.gallery, new Set(images.map((image) => (isRecord(image) ? image.id : undefined))), chapterIds);
    if (raw.bundle !== undefined) {
      const bundle = raw.bundle;
      const valid =
        isRecord(bundle) &&
        pathMember(entry.novel, 'bundle.path', bundle.path) &&
        integer(entry.novel, 'bundle.bytes', bundle.bytes, 2 ** 31) &&
        digestMember(entry.novel, 'bundle.sha256', bundle.sha256);
      if (!valid) {
        fail(entry.novel, 'manifest.bundle', 'bundle needs a path, bytes and sha256');
      }
    }
    if (raw.wiki !== undefined) {
      const wiki = raw.wiki;
      const valid =
        isRecord(wiki) &&
        pathMember(entry.novel, 'wiki.path', wiki.path) &&
        integer(entry.novel, 'wiki.bytes', wiki.bytes, LIMITS.wikiBytes) &&
        digestMember(entry.novel, 'wiki.sha256', wiki.sha256);
      if (!valid) fail(entry.novel, 'manifest.wiki', 'wiki needs a path, bytes and sha256');
    }
    if (entry.cover !== undefined && !images.some((image) => isRecord(image) && image.path === entry.cover)) {
      fail(entry.novel, 'manifest.cover', `the shard cover ${entry.cover} is not listed among the images`);
    }
    return violations.length > before ? undefined : (raw as unknown as ManifestFile);
  }

  function checkGallery(path: string, gallery: unknown, imageIds: Set<unknown>, chapterIds: Set<string>): void {
    if (gallery === undefined) return;
    if (!Array.isArray(gallery)) return fail(path, 'manifest.gallery', 'gallery must be a list');
    let named = 0;
    for (const [position, item] of gallery.entries()) {
      const where = `gallery[${position}]`;
      if (!isRecord(item)) {
        fail(path, 'manifest.gallery', `${where} is not an object`);
        continue;
      }
      rawMember(path, `${where}.kind`, item.kind, LIMITS.vocabularyBytes);
      if (item.role !== undefined) rawMember(path, `${where}.role`, item.role, LIMITS.vocabularyBytes);
      textMember(path, `${where}.name`, item.name, { required: true });
      textMember(path, `${where}.description`, item.description, { multiline: true, maximumBytes: LIMITS.descriptionBytes });
      if (item.firstChapter !== undefined && (typeof item.firstChapter !== 'string' || !chapterIds.has(item.firstChapter))) {
        fail(path, 'gallery.chapter', `${where}.firstChapter does not name a listed chapter`);
      }
      if (!Array.isArray(item.images) || item.images.some((id) => typeof id !== 'string')) fail(path, 'manifest.gallery', `${where}.images must be a list of image ids`);
      else {
        named += item.images.length;
        for (const id of item.images) if (!imageIds.has(id)) fail(path, 'gallery.image', `${where} names the image ${JSON.stringify(id)}, which is not listed`);
      }
    }
    if (named > LIMITS.imagesPerNovel || gallery.length > LIMITS.imagesPerNovel) fail(path, 'manifest.limits', `the gallery names more than ${LIMITS.imagesPerNovel} images`);
  }

  let feed: ChangeFile[] = [];
  if (typeof rawIndex.updates === 'string' && isCatalogPath(rawIndex.updates)) {
    const rawFeed = await readJSON(rawIndex.updates, LIMITS.updatesBytes);
    if (rawFeed !== undefined && !Array.isArray(rawFeed)) fail(rawIndex.updates, 'updates.shape', 'updates.json is a bare JSON array of changes');
    else if (rawFeed !== undefined) feed = checkFeed(rawIndex.updates, rawFeed, updatedAt, entries);
  }

  if (options.previous) await checkAgainstPrevious(options.previous);

  async function checkAgainstPrevious(previous: FileSource): Promise<void> {
    const before = await checkCatalog(previous);
    if (before.tree === undefined) return fail('index.json', 'previous.invalid', 'the previous tree does not satisfy the contract');
    const previousAt = parseInstant(before.tree.index.updatedAt);
    if (updatedAt !== undefined && previousAt !== undefined && updatedAt < previousAt) fail('index.json', 'at.backwards', 'updatedAt moved backwards from the previous tree');
    const current = new Set(feed.map((change) => `${change.id}\n${change.revision}\n${change.at}`));
    const oldestKept = Math.min(...feed.map((change) => parseInstant(change.at) ?? Infinity));
    for (const change of before.tree.feed) {
      if (current.has(`${change.id}\n${change.revision}\n${change.at}`)) continue;
      const at = parseInstant(change.at) ?? 0;
      if (feed.length < LIMITS.publishedUpdates || at > oldestKept) {
        fail('updates.json', 'updates.dropped', `the change of ${change.id} at ${change.at} was dropped though the feed has room or is newer than the oldest kept`);
      }
    }
    const newest = Math.max(...feed.map((change) => parseInstant(change.at) ?? -Infinity));
    const previousNewest = Math.max(...before.tree.feed.map((change) => parseInstant(change.at) ?? -Infinity));
    if (feed.length > 0 && before.tree.feed.length > 0 && newest < previousNewest) fail('updates.json', 'at.backwards', 'the newest change moved backwards from the previous tree');
  }

  function checkFeed(path: string, list: unknown[], published: number | undefined, listed: EntryFile[]): ChangeFile[] {
    if (list.length > LIMITS.readableUpdates) fail(path, 'updates.limits', `it lists ${list.length} changes, more than the ${LIMITS.readableUpdates} a reader reads`);
    else if (options.strict && list.length > LIMITS.publishedUpdates) {
      fail(path, 'updates.limits', `it lists ${list.length} changes, more than the ${LIMITS.publishedUpdates} a published feed holds`);
    }
    const changes: ChangeFile[] = [];
    for (const [position, change] of list.entries()) {
      const where = `${path}[${position}]`;
      if (!isRecord(change)) {
        fail(path, 'updates.shape', `${where} is not an object`);
        continue;
      }
      const before = violations.length;
      if (typeof change.id !== 'string' || !isCanonicalNovelId(change.id)) fail(path, 'entry.id', `${where}.id is not a canonical novel id`);
      revisionMember(path, change.revision);
      integer(path, `${where}.chapters`, change.chapters, LIMITS.chaptersPerNovel);
      const at = instantMember(path, `${where}.at`, change.at);
      if (at !== undefined && published !== undefined && at > published) fail(path, 'at.future', `${where}.at is after the index's updatedAt`);
      if (violations.length === before) changes.push(change as unknown as ChangeFile);
    }
    const newest = new Map<string, ChangeFile>();
    for (const change of changes) {
      const held = newest.get(change.id);
      if (held === undefined || (parseInstant(change.at) ?? 0) > (parseInstant(held.at) ?? 0)) newest.set(change.id, change);
    }
    for (const entry of listed) {
      const latest = newest.get(entry.id);
      if (latest !== undefined && latest.revision !== entry.revision) {
        fail(path, 'updates.stale', `the newest change of ${entry.id} names revision ${latest.revision} but the shard lists ${entry.revision}`);
      }
    }
    return changes;
  }

  const tree: CatalogTree | undefined = indexComplete ? { index: rawIndex as unknown as IndexFile, entries, feed } : undefined;
  return { violations, tree, files };
}
