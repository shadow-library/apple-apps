import { createHash } from 'node:crypto';
import { closeSync, existsSync, fsyncSync, lstatSync, mkdirSync, openSync, readFileSync, readdirSync, realpathSync, renameSync, rmSync, rmdirSync, writeSync } from 'node:fs';
import { basename, dirname, join, resolve, sep } from 'node:path';

import { canonicalJSON, formatJSON } from './canonical-json';
import { checkCatalog, directorySource, memorySource, type Violation } from './check-catalog';
import { CATALOG_FORMAT, CATALOG_VERSION, LIMITS } from './catalog-limits';
import { CatalogToolError } from './catalog-error';
import type { ChangeFile, ChapterFile, EntryFile, ImageFile, IndexFile, ManifestFile } from './catalog-types';
import { formatInstant, isCatalogPath, parseInstant } from './catalog-text';
import { readSource, type SourceNovel } from './source-reader';
import { readZip, writeZip } from './zip';

export interface PublishOptions {
  source: string;
  out: string;
  now: number;
  prune?: boolean;
  shardSize?: number;
  zipThreshold?: number;
  afterWrite?: (path: string) => void;
}

export interface PublishResult {
  written: string[];
  unchanged: number;
  removed: string[];
  changes: ChangeFile[];
  warnings: string[];
}

const DEFAULT_SHARD_SIZE = 500;
const DEFAULT_ZIP_THRESHOLD = 256 << 10;
const REVISION_DOMAIN = 'com.shadow.apps.reader.catalog.revision.v1';

const sha256 = (data: Uint8Array): string => createHash('sha256').update(data).digest('hex');
const compare = (left: string, right: string): number => (left < right ? -1 : left > right ? 1 : 0);
const byId = (left: { id: string }, right: { id: string }): number => compare(left.id, right.id);

const hash8 = (data: Uint8Array): string => sha256(data).slice(0, 8);

function describe(violations: Violation[]): string {
  return violations
    .slice(0, 20)
    .map((violation) => `${violation.path}: [${violation.rule}] ${violation.message}`)
    .join('\n');
}

function buildNovel(novel: SourceNovel, files: Map<string, Buffer>): { manifest: ManifestFile; entry: Omit<EntryFile, 'updatedAt' | 'novel'> } {
  const base = `novels/${novel.id}`;
  const chapters: ChapterFile[] = novel.chapters.map((chapter) => {
    const path = `${base}/chapters/${chapter.sha256}.md`;
    files.set(path, chapter.body);
    return { id: chapter.id, number: chapter.number, title: chapter.title, words: chapter.words, sha256: chapter.sha256, bytes: chapter.body.length, path };
  });
  const images: ImageFile[] = novel.images.map((image) => {
    const path = `${base}/images/${image.sha256}.${image.extension}`;
    files.set(path, image.data);
    return { id: image.id, role: image.role, chapter: image.chapter, sha256: image.sha256, bytes: image.data.length, path, file: image.file, caption: image.caption };
  });
  const gallery = novel.gallery.length > 0 ? novel.gallery : undefined;
  const genres = novel.genres.length > 0 ? novel.genres : undefined;
  const metadata = {
    title: novel.title,
    author: novel.author,
    description: novel.description,
    genres,
    tags: novel.tags,
    language: novel.language,
    kind: novel.kind,
    status: novel.status,
    plannedChapters: novel.plannedChapters,
  };
  const revision = sha256(
    Buffer.from(
      canonicalJSON({
        domain: REVISION_DOMAIN,
        metadata,
        chapters: chapters.map(({ path: _path, ...rest }) => rest),
        images: images.map(({ path: _path, ...rest }) => rest),
        gallery,
      })
    )
  ).slice(0, 16);
  const manifest: ManifestFile = { id: novel.id, revision, status: novel.status, chapters, images, gallery };
  const cover = images.find((image) => image.id === novel.coverImage)?.path;
  const entry = {
    id: novel.id,
    revision,
    status: novel.status,
    title: novel.title,
    author: novel.author,
    language: novel.language,
    kind: novel.kind,
    genres,
    tags: novel.tags,
    description: novel.description,
    chapters: chapters.length,
    plannedChapters: novel.plannedChapters,
    words: chapters.reduce((sum, chapter) => sum + chapter.words, 0),
    cover,
  };
  return { manifest, entry };
}

interface PreviousShard {
  path: string;
  data: Buffer;
  json: Buffer;
  sha256: string;
}

interface Previous {
  index?: Record<string, unknown>;
  updatedAt?: number;
  entries: Map<string, EntryFile>;
  feed: ChangeFile[];
  shards: Map<number, PreviousShard>;
  warnings: string[];
}

const isRecord = (value: unknown): value is Record<string, unknown> => typeof value === 'object' && value !== null && !Array.isArray(value);

function realOrResolved(path: string): string {
  let existing = resolve(path);
  const rest: string[] = [];
  while (!existsSync(existing)) {
    rest.unshift(basename(existing));
    existing = dirname(existing);
  }
  return join(realpathSync(existing), ...rest);
}

function ensureOutside(source: string, out: string): void {
  const inside = (parent: string, child: string): boolean => child === parent || child.startsWith(parent + sep);
  const realSource = realOrResolved(source);
  const realOut = realOrResolved(out);
  if (inside(realSource, realOut) || inside(realOut, realSource)) {
    throw new CatalogToolError('publish.unsafe_location', 'the source and the output directory must not contain each other');
  }
}

function refuseSymbolicLinks(root: string, path: string): void {
  let current = root;
  for (const part of path.split('/')) {
    current = join(current, part);
    if (lstatExists(current) && lstatSync(current).isSymbolicLink()) {
      throw new CatalogToolError('publish.unsafe_location', `${path} passes through a symbolic link in the output directory`);
    }
  }
}

function lstatExists(path: string): boolean {
  try {
    lstatSync(path);
    return true;
  } catch {
    return false;
  }
}

function newestInstant(previous: Previous): number {
  return Math.max(previous.updatedAt ?? Number.NEGATIVE_INFINITY, ...previous.feed.map((change) => parseInstant(change.at) ?? Number.NEGATIVE_INFINITY));
}

function loadPrevious(root: string): Previous {
  const previous: Previous = { entries: new Map(), feed: [], shards: new Map(), warnings: [] };
  const read = (path: string): Buffer | undefined => {
    try {
      refuseSymbolicLinks(root, path);
      return existsSync(join(root, path)) ? readFileSync(join(root, path)) : undefined;
    } catch (error) {
      if (error instanceof CatalogToolError) throw error;
      previous.warnings.push(`${path} of the previous tree cannot be read and is skipped`);
      return undefined;
    }
  };
  const indexData = read('index.json');
  if (indexData === undefined) return previous;
  let index: unknown;
  try {
    index = JSON.parse(indexData.toString('utf8'));
  } catch {
    throw new CatalogToolError(
      'publish.invalid_previous',
      `${join(root, 'index.json')} is not JSON, so the catalog's history cannot be carried over; remove it to start a new history`
    );
  }
  if (!isRecord(index)) throw new CatalogToolError('publish.invalid_previous', `${join(root, 'index.json')} is not a JSON object`);
  previous.index = index;
  previous.updatedAt = typeof index.updatedAt === 'string' ? parseInstant(index.updatedAt) : undefined;

  for (const shard of Array.isArray(index.shards) ? index.shards : []) {
    if (!isRecord(shard) || typeof shard.path !== 'string' || !isCatalogPath(shard.path)) continue;
    const data = read(shard.path);
    if (data === undefined) {
      previous.warnings.push(`${shard.path} of the previous tree is missing, so its novels are published as new`);
      continue;
    }
    let json = data;
    try {
      if (shard.path.toLowerCase().endsWith('.zip')) json = readZip(data, 4, LIMITS.shardJSONBytes).filter((member) => !member.isDirectory)[0].data;
      const list: unknown = JSON.parse(json.toString('utf8'));
      if (!Array.isArray(list)) throw new Error('not a list');
      for (const entry of list) {
        if (isRecord(entry) && typeof entry.id === 'string' && typeof entry.revision === 'string') previous.entries.set(entry.id, entry as unknown as EntryFile);
      }
    } catch {
      previous.warnings.push(`${shard.path} of the previous tree cannot be read and is skipped`);
      continue;
    }
    const number = /^shards\/(\d+)/.exec(shard.path)?.[1];
    if (number !== undefined) previous.shards.set(Number(number), { path: shard.path, data, json, sha256: sha256(data) });
  }

  if (typeof index.updates === 'string' && isCatalogPath(index.updates)) {
    const data = read(index.updates);
    try {
      const list: unknown = data === undefined ? [] : JSON.parse(data.toString('utf8'));
      if (!Array.isArray(list)) throw new Error('not a list');
      for (const change of list) {
        const valid =
          isRecord(change) &&
          typeof change.id === 'string' &&
          typeof change.revision === 'string' &&
          Number.isInteger(change.chapters) &&
          typeof change.at === 'string' &&
          parseInstant(change.at) !== undefined;
        if (valid) previous.feed.push(change as unknown as ChangeFile);
        else previous.warnings.push('a change in the previous updates feed is unreadable and is dropped');
      }
    } catch {
      previous.warnings.push(`${index.updates} of the previous tree cannot be read; its history is dropped`);
    }
  }
  return previous;
}

function writeIfChanged(root: string, path: string, data: Buffer): boolean {
  refuseSymbolicLinks(root, path);
  const location = join(root, path);
  if (lstatExists(location) && lstatSync(location).isFile() && readFileSync(location).equals(data)) return false;
  mkdirSync(dirname(location), { recursive: true });
  refuseSymbolicLinks(root, path);
  const temporary = `${location}.${process.pid}.partial`;
  const handle = openSync(temporary, 'w');
  try {
    writeSync(handle, data);
    fsyncSync(handle);
  } finally {
    closeSync(handle);
  }
  renameSync(temporary, location);
  return true;
}

function listFiles(root: string, directory: string): string[] {
  const folder = join(root, directory);
  if (!lstatExists(folder)) return [];
  if (lstatSync(folder).isSymbolicLink()) throw new CatalogToolError('publish.unsafe_location', `${directory} in the output directory is a symbolic link`);
  const found: string[] = [];
  for (const entry of readdirSync(folder, { withFileTypes: true })) {
    const path = `${directory}/${entry.name}`;
    if (entry.isDirectory()) found.push(...listFiles(root, path));
    else found.push(path);
  }
  return found;
}

function removeEmptyDirectories(root: string, directory: string): void {
  const folder = join(root, directory);
  if (!lstatExists(folder) || lstatSync(folder).isSymbolicLink()) return;
  for (const entry of readdirSync(folder, { withFileTypes: true })) if (entry.isDirectory()) removeEmptyDirectories(root, `${directory}/${entry.name}`);
  if (readdirSync(folder).length === 0) rmdirSync(folder);
}

function rank(path: string): number {
  if (path === 'index.json') return 4;
  if (path === 'updates.json') return 3;
  if (path.startsWith('shards/')) return 2;
  return path.includes('/novel-') && path.endsWith('.json') ? 1 : 0;
}

function sweepPartials(root: string): void {
  for (const directory of ['', 'shards', 'novels']) {
    const folder = join(root, directory);
    if (!lstatExists(folder) || lstatSync(folder).isSymbolicLink()) continue;
    const names =
      directory === ''
        ? readdirSync(folder).filter((name) => name.endsWith('.partial'))
        : listFiles(root, directory)
            .filter((path) => path.endsWith('.partial'))
            .map((path) => path.slice(directory.length + 1));
    for (const name of names) rmSync(join(folder, name), { force: true });
  }
}

export async function publishCatalog(options: PublishOptions): Promise<PublishResult> {
  ensureOutside(options.source, options.out);
  const catalog = readSource(options.source);
  const shardSize = options.shardSize ?? catalog.shardSize ?? DEFAULT_SHARD_SIZE;
  const zipThreshold = options.zipThreshold ?? catalog.zipThreshold ?? DEFAULT_ZIP_THRESHOLD;
  if (!Number.isInteger(shardSize) || shardSize < 1 || shardSize > LIMITS.entriesPerShard) {
    throw new CatalogToolError('usage', `the shard size must be an integer from 1 to ${LIMITS.entriesPerShard}`);
  }
  const now = Math.floor(options.now / 1_000) * 1_000;

  mkdirSync(options.out, { recursive: true });
  const out = realpathSync(options.out);
  for (const directory of ['novels', 'shards']) refuseSymbolicLinks(out, directory);
  sweepPartials(out);
  const previous = loadPrevious(out);
  const warnings = [...catalog.warnings, ...previous.warnings];
  const stamp = Math.max(now, newestInstant(previous) + 1_000);

  const files = new Map<string, Buffer>();
  const entries: EntryFile[] = [];
  const changes: ChangeFile[] = [];
  for (const novel of catalog.novels) {
    const { manifest, entry } = buildNovel(novel, files);
    const manifestData = formatJSON(manifest);
    const novelPath = `novels/${novel.id}/novel-${hash8(manifestData)}.json`;
    files.set(novelPath, manifestData);
    const held = previous.entries.get(novel.id);
    const unchanged = held !== undefined && held.revision === entry.revision && held.updatedAt !== undefined;
    entries.push({ ...entry, novel: novelPath, updatedAt: unchanged ? held.updatedAt : formatInstant(stamp) });
    if (!unchanged) changes.push({ id: novel.id, revision: entry.revision, chapters: entry.chapters, at: formatInstant(stamp) });
  }
  entries.sort(byId);
  changes.sort(byId);

  const shards: IndexFile['shards'] = [];
  for (let start = 0, number = 0; start < entries.length; start += shardSize, number += 1) {
    const chunk = entries.slice(start, start + shardSize);
    const json = formatJSON(chunk);
    const zipped = json.length > zipThreshold;
    const name = String(number).padStart(4, '0');
    const path = `shards/${name}-${hash8(json)}.json${zipped ? '.zip' : ''}`;
    const held = previous.shards.get(number);
    const reusable = held !== undefined && held.path === path && held.json.equals(json) && lstatExists(join(out, path));
    const data = reusable ? held.data : zipped ? writeZip(`${name}.json`, json) : json;
    files.set(path, data);
    shards.push({ path, count: chunk.length, bytes: data.length, sha256: sha256(data) });
  }

  const feedChanges = [...previous.feed];
  const latest = new Map<string, ChangeFile>();
  for (const change of feedChanges) {
    const held = latest.get(change.id);
    if (held === undefined || (parseInstant(change.at) ?? 0) >= (parseInstant(held.at) ?? 0)) latest.set(change.id, change);
  }
  for (const change of changes) if (latest.get(change.id)?.revision !== change.revision) feedChanges.push(change);
  const feed = feedChanges
    .sort((left, right) => (parseInstant(right.at) ?? 0) - (parseInstant(left.at) ?? 0) || byId(left, right) || compare(left.revision, right.revision))
    .slice(0, LIMITS.publishedUpdates);
  files.set('updates.json', formatJSON(feed));

  const index: IndexFile = {
    format: CATALOG_FORMAT,
    version: CATALOG_VERSION,
    name: catalog.name,
    contact: catalog.contact,
    updatedAt: formatInstant(stamp),
    count: entries.length,
    shards,
    updates: 'updates.json',
    capabilities: {},
  };
  const previousIndex = previous.index === undefined ? undefined : canonicalJSON({ ...previous.index, updatedAt: '' });
  if (previousIndex === canonicalJSON({ ...index, updatedAt: '' }) && previous.updatedAt !== undefined) index.updatedAt = formatInstant(previous.updatedAt);
  files.set('index.json', formatJSON(index));

  const verdict = await checkCatalog(memorySource(files), { strict: true });
  if (verdict.violations.length > 0) throw new CatalogToolError('publish.invalid_tree', `the catalog would not satisfy the contract:\n${describe(verdict.violations)}`);

  const written: string[] = [];
  let unchanged = 0;
  for (const path of [...files.keys()].sort((left, right) => rank(left) - rank(right) || (left < right ? -1 : 1))) {
    if (writeIfChanged(out, path, files.get(path) as Buffer)) written.push(path);
    else unchanged += 1;
    options.afterWrite?.(path);
  }

  const removed: string[] = [];
  const kept = new Set(files.keys());
  const stale = [...listFiles(out, 'shards'), ...(options.prune ? listFiles(out, 'novels') : [])].filter((path) => !kept.has(path));
  for (const path of stale.sort()) {
    rmSync(join(out, path));
    removed.push(path);
  }
  if (options.prune) removeEmptyDirectories(out, 'novels');
  removeEmptyDirectories(out, 'shards');

  const final = await checkCatalog(directorySource(out), { strict: true });
  if (final.violations.length > 0) throw new CatalogToolError('publish.invalid_tree', `the published tree does not satisfy the contract:\n${describe(final.violations)}`);
  return { written, unchanged, removed, changes, warnings };
}
