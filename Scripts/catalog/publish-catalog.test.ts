import { afterEach, beforeEach, describe, expect, test } from 'bun:test';
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, readdirSync, renameSync, rmSync, statSync, symlinkSync, truncateSync, utimesSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { join } from 'node:path';

import { formatJSON } from './canonical-json';
import { publishCatalog } from './build-catalog';
import { CatalogToolError } from './catalog-error';
import { LIMITS } from './catalog-limits';
import { checkCatalog, directorySource } from './check-catalog';
import { GENRES, TAGS } from './vocabulary';
import { readZip, writeZip } from './zip';
import { chapter, type TestChapter, novel, PNG, removeDirectory, temporaryDirectory, write, writeSource } from './test-support';

const T1 = Date.parse('2026-12-01T09:00:00Z');
const T2 = Date.parse('2026-12-05T09:00:00Z');

let root: string;
let source: string;
let out: string;

beforeEach(() => {
  root = temporaryDirectory();
  source = join(root, 'source');
  out = join(root, 'out');
});

afterEach(() => removeDirectory(root));

const json = (path: string): any => JSON.parse(readFileSync(join(out, path), 'utf8'));
const shard = (number: number): any[] => {
  const path = json('index.json').shards[number]?.path;
  if (path === undefined) return [];
  const data = readFileSync(join(out, path));
  return JSON.parse((path.endsWith('.zip') ? readZip(data)[0].data : data).toString('utf8'));
};
const manifestOf = (id: string): any => json(json('index.json').shards.flatMap((_: unknown, number: number) => shard(number)).find((entry: any) => entry.id === id).novel);

function snapshot(directory: string, prefix = ''): Record<string, string> {
  const files: Record<string, string> = {};
  for (const entry of readdirSync(join(directory, prefix), { withFileTypes: true })) {
    const path = prefix === '' ? entry.name : `${prefix}/${entry.name}`;
    if (entry.isDirectory()) Object.assign(files, snapshot(directory, path));
    else files[path] = readFileSync(join(directory, path)).toString('base64');
  }
  return files;
}

function rewriteIndexShard(path: string, data: Buffer): void {
  const index = json('index.json');
  index.shards[0].bytes = data.length;
  index.shards[0].sha256 = createHash('sha256').update(data).digest('hex');
  write(out, 'index.json', formatJSON(index));
  expect(index.shards[0].path).toBe(path);
}

async function failure(action: Promise<unknown>): Promise<CatalogToolError> {
  try {
    await action;
  } catch (error) {
    if (error instanceof CatalogToolError) return error;
    throw error;
  }
  throw new Error('expected a CatalogToolError');
}

describe('publishCatalog', () => {
  test('should produce a tree the conformance check accepts', async () => {
    writeSource(source, [novel('alpha'), novel('beta')]);
    await publishCatalog({ source, out, now: T1 });
    const result = await checkCatalog(directorySource(out));
    expect(result.violations).toEqual([]);
    expect(result.tree?.entries.map((entry) => entry.id)).toEqual(['alpha', 'beta']);
  });

  test('should publish genres in the entry, and leave a novel without any as it was', async () => {
    writeSource(source, [novel('alpha', undefined, { genres: ['Fantasy', 'Slice of Life'] }), novel('beta')]);
    await publishCatalog({ source, out, now: T1 });
    expect(shard(0).map((entry) => entry.genres)).toEqual([['Fantasy', 'Slice of Life'], undefined]);
    const { alpha, beta } = Object.fromEntries(shard(0).map((entry) => [entry.id, entry.revision]));

    writeSource(source, [novel('alpha', undefined, { genres: ['Fantasy'] }), novel('beta', undefined, { genres: [] })]);
    await publishCatalog({ source, out, now: T2 });
    expect(shard(0)[0].revision).not.toBe(alpha);
    expect(shard(0)[1].revision).toBe(beta);
  });

  test('should refuse a genre list that is too long, repeats a genre, is not a list or leaves the fixed list', async () => {
    for (const genres of [Array.from({ length: LIMITS.genres + 1 }, (_, index) => `g${index}`), ['Fantasy', 'Fantasy'], 'Fantasy', [''], ['Gothic']]) {
      writeSource(source, [novel('alpha', undefined, { genres })]);
      expect((await failure(publishCatalog({ source, out, now: T1 }))).code).toStartWith('source.');
    }
  });

  test('should publish one name for each meaning, and a tag nobody listed as a new one', async () => {
    const meta = { genres: ['SF', 'science fiction', 'Xianxia', 'Wuxia'], tags: ['smut', 'Adult', 'nobles', 'Aristocracy', 'slow burn', 'Lighthouse Keeping', 'Fantasy'] };
    writeSource(source, [novel('alpha', undefined, meta)]);
    const { warnings } = await publishCatalog({ source, out, now: T1 });
    expect(shard(0)[0].genres).toEqual(['Sci-fi', 'Eastern Fantasy']);
    expect(shard(0)[0].tags).toEqual(['Mature', 'Aristocracy', 'Slow Romance', 'Lighthouse Keeping', 'Fantasy']);
    expect(warnings).toContain('alpha tag is published as "Aristocracy" instead of "nobles"');
    expect(warnings).toContain('alpha tag "Lighthouse Keeping" is not in tags.json and is published as a new tag');
    expect(warnings).toContain('alpha tag "Fantasy" names a genre, which belongs under genres');
  });

  test('should say so when a genre is one of the known tags', async () => {
    writeSource(source, [novel('alpha', undefined, { genres: ['Harem'] })]);
    const error = await failure(publishCatalog({ source, out, now: T1 }));
    expect(error.code).toBe('source.unknown_genre');
    expect(error.message).toContain('list it under tags');
  });

  test('should refuse a published genre outside the fixed list', async () => {
    writeSource(source, [novel('alpha', undefined, { genres: ['Fantasy'] })]);
    await publishCatalog({ source, out, now: T1 });
    const entries = shard(0);
    entries[0].genres = ['Gothic'];
    const path = json('index.json').shards[0].path;
    const data = Buffer.from(formatJSON(entries));
    write(out, path, data);
    rewriteIndexShard(path, data);
    expect((await checkCatalog(directorySource(out))).violations.map((violation) => violation.rule)).toContain('entry.genres');
  });

  test('should share the frozen genre list with the app, and name every genre and tag once', () => {
    const frozen = JSON.parse(readFileSync(join(import.meta.dir, '../../Packages/ReaderKit/Fixtures/catalog-contract/genres-v1.json'), 'utf8'));
    expect([...GENRES]).toEqual(frozen);
    const spellings = [...GENRES, ...Object.entries(TAGS).flatMap(([tag, aliases]) => [tag, ...aliases])].map((name) => name.toLowerCase());
    expect(spellings.filter((name, index) => spellings.indexOf(name) !== index)).toEqual([]);
    expect(spellings.filter((name) => name.includes('adapted') || Buffer.byteLength(name) > LIMITS.tagBytes)).toEqual([]);
  });

  test('should write bare arrays and content-addressed chapter paths', async () => {
    writeSource(source, [novel('alpha')]);
    await publishCatalog({ source, out, now: T1 });
    expect(Array.isArray(json('updates.json'))).toBe(true);
    expect(Array.isArray(shard(0))).toBe(true);
    const manifest = manifestOf('alpha');
    for (const entry of manifest.chapters) expect(entry.path).toBe(`novels/alpha/chapters/${entry.sha256}.md`);
  });

  test('should be deterministic across output directories and byte-stable on repeat', async () => {
    writeSource(source, [novel('alpha'), novel('beta')]);
    const other = join(root, 'other');
    await publishCatalog({ source, out, now: T1 });
    await publishCatalog({ source, out: other, now: T1 });
    expect(snapshot(out)).toEqual(snapshot(other));
    const before = snapshot(out);
    const again = await publishCatalog({ source, out, now: T2 });
    expect(again.written).toEqual([]);
    expect(again.changes).toEqual([]);
    expect(snapshot(out)).toEqual(before);
  });

  test('should not rewrite an unchanged file, so its modification time survives', async () => {
    writeSource(source, [novel('alpha')]);
    await publishCatalog({ source, out, now: T1 });
    const target = join(out, 'index.json');
    utimesSync(target, 1_000, 1_000);
    await publishCatalog({ source, out, now: T2 });
    expect(statSync(target).mtimeMs).toBe(1_000_000);
  });

  test('should keep the revision of a novel whose content did not change', async () => {
    writeSource(source, [novel('alpha'), novel('beta')]);
    await publishCatalog({ source, out, now: T1 });
    const revision = manifestOf('alpha').revision;
    write(source, 'beta/chapters/02-b.md', '---\nid: beta-b\ntitle: B\n---\nRevised.\n');
    const result = await publishCatalog({ source, out, now: T2 });
    expect(manifestOf('alpha').revision).toBe(revision);
    expect(result.changes.map((change) => change.id)).toEqual(['beta']);
    const entries = shard(0);
    expect(entries[0].updatedAt).toBe('2026-12-01T09:00:00Z');
    expect(entries[1].updatedAt).toBe('2026-12-05T09:00:00Z');
  });

  test('should change the revision for a metadata-only edit and report it as a change', async () => {
    writeSource(source, [novel('alpha')]);
    await publishCatalog({ source, out, now: T1 });
    const revision = manifestOf('alpha').revision;
    writeSource(source, [novel('alpha', undefined, { description: 'New blurb.' })]);
    const result = await publishCatalog({ source, out, now: T2 });
    expect(manifestOf('alpha').revision).not.toBe(revision);
    expect(result.changes).toHaveLength(1);
    expect(result.written.filter((path) => path.includes('/chapters/'))).toEqual([]);
  });

  test('should derive stable chapter ids from file names when front matter has none', async () => {
    writeSource(source, [novel('alpha', [{ file: '01-the-start.md', text: '# The Start\nHello there.\n' }, { file: '02-the-end.md', text: '# The End\nBye now.\n' }])]);
    await publishCatalog({ source, out, now: T1 });
    expect(manifestOf('alpha').chapters.map((entry: any) => [entry.id, entry.number, entry.title])).toEqual([
      ['the-start', 1, 'The Start'],
      ['the-end', 2, 'The End'],
    ]);
    removeDirectory(source);
    writeSource(source, [novel('alpha', [{ file: '05-the-start.md', text: '# The Start\nHello there.\n' }, { file: '09-the-end.md', text: '# The End\nBye now.\n' }])]);
    await publishCatalog({ source, out, now: T2 });
    expect(manifestOf('alpha').chapters.map((entry: any) => entry.id)).toEqual(['the-start', 'the-end']);
  });

  test('should order chapters by number-aware file name', async () => {
    const chapters = ['10-j.md', '2-b.md', '1-a.md'].map((file) => chapter(file, file.slice(0, -3), file));
    writeSource(source, [novel('alpha', chapters)]);
    await publishCatalog({ source, out, now: T1 });
    expect(manifestOf('alpha').chapters.map((entry: any) => entry.id)).toEqual(['1-a', '2-b', '10-j']);
  });

  test('should normalise line endings and the byte order mark before hashing', async () => {
    writeSource(source, [novel('alpha', [{ file: '01-a.md', text: '﻿---\r\nid: a\r\ntitle: A\r\n---\r\nOne.\r\n\r\nTwo.\r\n\r\n' }])]);
    await publishCatalog({ source, out, now: T1 });
    const body = readFileSync(join(out, manifestOf('alpha').chapters[0].path), 'utf8');
    expect(body).toBe('One.\n\nTwo.\n');
  });

  test('should count words of Latin and CJK text', async () => {
    writeSource(source, [novel('alpha', [chapter('01-a.md', 'a', 'A', 'One two three. 新月の夜')])]);
    await publishCatalog({ source, out, now: T1 });
    expect(manifestOf('alpha').chapters[0].words).toBe(3 + 4);
  });

  test('should sanitise text with a warning but never change an id', async () => {
    writeSource(source, [novel('alpha', undefined, { title: '  Zero​width‮ title\n ' })]);
    const result = await publishCatalog({ source, out, now: T1 });
    expect(shard(0)[0].title).toBe('Zerowidth title');
    expect(result.warnings.join('\n')).toContain('title was normalised');
  });

  test.each([
    ['an id with a space', 'bad id'],
    ['an id with a slash', 'a/b'],
    ['a dot id', '..'],
    ['an id with a decomposed accent', 'café'],
    ['an id with an upper-case UUID suffix', 'salt-3F2504E0-4F89-11D3-9A0C-0305E82C3301'],
    ['an empty id', ''],
  ])('should fail on %s instead of cleaning it', async (_label, id) => {
    writeSource(source, [novel('alpha', undefined, { id })]);
    expect((await failure(publishCatalog({ source, out, now: T1 }))).code).toBe('source.invalid_id');
  });

  test('should accept a lower-case UUID suffix', async () => {
    writeSource(source, [novel('alpha', undefined, { id: 'salt-3f2504e0-4f89-11d3-9a0c-0305e82c3301' })]);
    await publishCatalog({ source, out, now: T1 });
    expect(existsSync(join(out, 'novels/salt-3f2504e0-4f89-11d3-9a0c-0305e82c3301'))).toBe(true);
  });

  test('should fail on duplicate novel ids, chapter ids and chapter numbers', async () => {
    writeSource(source, [novel('alpha'), { ...novel('alpha'), folder: 'second' }]);
    expect((await failure(publishCatalog({ source, out, now: T1 }))).code).toBe('source.duplicate');
    removeDirectory(source);
    writeSource(source, [novel('alpha', [chapter('01-a.md', 'x', 'A'), chapter('02-b.md', 'x', 'B')])]);
    expect((await failure(publishCatalog({ source, out, now: T1 }))).code).toBe('source.duplicate');
    removeDirectory(source);
    const numbered = (file: string, id: string): TestChapter => ({ file, text: `---\nid: ${id}\nnumber: 4\ntitle: ${id}\n---\nx\n` });
    writeSource(source, [novel('alpha', [numbered('1.md', 'a'), numbered('2.md', 'b')])]);
    expect((await failure(publishCatalog({ source, out, now: T1 }))).code).toBe('source.duplicate');
  });

  test('should fail on a chapter without a title, an unknown front matter key and unknown novel members', async () => {
    writeSource(source, [novel('alpha', [{ file: '01-a.md', text: 'No heading here.\n' }])]);
    expect((await failure(publishCatalog({ source, out, now: T1 }))).code).toBe('source.invalid_text');
    removeDirectory(source);
    writeSource(source, [novel('alpha', [{ file: '01-a.md', text: '---\ntitel: A\n---\nx\n' }])]);
    expect((await failure(publishCatalog({ source, out, now: T1 }))).code).toBe('source.invalid_chapter');
    removeDirectory(source);
    writeSource(source, [novel('alpha', undefined, { auther: 'x' })]);
    expect((await failure(publishCatalog({ source, out, now: T1 }))).code).toBe('source.invalid');
  });

  test('should fail on a title over the byte limit rather than truncating it', async () => {
    writeSource(source, [novel('alpha', undefined, { title: 'x'.repeat(LIMITS.textBytes + 1) })]);
    expect((await failure(publishCatalog({ source, out, now: T1 }))).code).toBe('source.too_large');
  });

  test('should publish a cover and a scene image with hashed paths', async () => {
    writeSource(source, [novel('alpha', [chapter('01-a.md', 'a', 'A')], { cover: 'cover.png', images: [{ file: 'scene.png', role: 'scene', chapter: 'a' }] })]);
    write(source, 'alpha/cover.png', PNG);
    write(source, 'alpha/scene.png', Buffer.concat([PNG, Buffer.from([0])]));
    await publishCatalog({ source, out, now: T1 });
    const manifest = manifestOf('alpha');
    expect(manifest.images.map((image: any) => [image.id, image.role, image.chapter])).toEqual([
      ['cover', 'cover', undefined],
      ['scene', 'scene', 'a'],
    ]);
    expect(shard(0)[0].cover).toBe(manifest.images[0].path);
  });

  test('should publish captions, the gallery and the path of an image a chapter names', async () => {
    const images = [
      { file: 'images/tower.png', role: 'reference', caption: 'By night' },
      { file: 'images/gale.png', role: 'scene', chapter: 'a' },
    ];
    const gallery = [
      { kind: 'location', name: 'The Tower', description: 'Old.\nTall.', firstChapter: 'a', images: ['tower'] },
      { kind: 'character', role: 'female lead', name: 'Mara', images: ['tower'] },
    ];
    writeSource(source, [novel('alpha', [chapter('01-a.md', 'a', 'A', 'She looked.\n\n![Gale](images/gale.png)')], { images, gallery })]);
    write(source, 'alpha/images/tower.png', PNG);
    write(source, 'alpha/images/gale.png', Buffer.concat([PNG, Buffer.from([0])]));
    await publishCatalog({ source, out, now: T1 });
    const manifest = manifestOf('alpha');
    expect(manifest.images.map((image: any) => [image.id, image.file, image.caption])).toEqual([
      ['gale', 'images/gale.png', undefined],
      ['tower', undefined, 'By night'],
    ]);
    expect(manifest.gallery).toEqual(gallery);

    writeSource(source, [novel('alpha', [chapter('01-a.md', 'a', 'A', 'She looked.\n\n![Gale](images/gale.png)')], { images, gallery: [{ ...gallery[0], description: 'Older.' }] })]);
    expect((await publishCatalog({ source, out, now: T2 })).changes.map((change) => change.id)).toEqual(['alpha']);
  });

  test('should refuse a gallery entry that names an unlisted image, chapter or kind', async () => {
    const entry = { kind: 'item', name: 'Pen', images: ['pen'] };
    const cases: [object, string][] = [
      [{ ...entry, images: ['quill'] }, 'source.invalid_image'],
      [{ ...entry, images: [] }, 'source.invalid'],
      [{ ...entry, firstChapter: 'z' }, 'source.invalid'],
      [{ ...entry, kind: 'pen' }, 'source.invalid'],
      [{ ...entry, role: 'side' }, 'source.invalid'],
      [{ ...entry, kind: 'character', role: 'hero' }, 'source.invalid'],
      [{ ...entry, secret: 'x' }, 'source.invalid'],
    ];
    for (const [gallery, code] of cases) {
      writeSource(source, [novel('alpha', [chapter('01-a.md', 'a', 'A')], { images: [{ file: 'pen.png', role: 'reference' }], gallery: [gallery] })]);
      write(source, 'alpha/pen.png', PNG);
      expect((await failure(publishCatalog({ source, out, now: T1 }))).code).toBe(code);
    }
  });

  test('should refuse an image outside the novel folder, with the wrong bytes or naming a missing chapter', async () => {
    write(source, 'outside.png', PNG);
    writeSource(source, [novel('alpha', [chapter('01-a.md', 'a', 'A')], { cover: '../outside.png' })]);
    expect((await failure(publishCatalog({ source, out, now: T1 }))).code).toBe('source.invalid_image');
    writeSource(source, [novel('alpha', [chapter('01-a.md', 'a', 'A')], { cover: 'fake.png' })]);
    write(source, 'alpha/fake.png', 'not a png');
    expect((await failure(publishCatalog({ source, out, now: T1 }))).code).toBe('source.invalid_image');
    writeSource(source, [novel('alpha', [chapter('01-a.md', 'a', 'A')], { images: [{ file: 'fake.png', role: 'scene', chapter: 'zzz' }] })]);
    expect((await failure(publishCatalog({ source, out, now: T1 }))).code).toBe('source.invalid_image');
  });

  test('should split shards by size, never list an id twice and make count the sum', async () => {
    writeSource(source, ['e', 'a', 'd', 'b', 'c'].map((id) => novel(id)), { shardSize: 2 });
    await publishCatalog({ source, out, now: T1 });
    const index = json('index.json');
    expect(index.shards.map((shard: any) => shard.count)).toEqual([2, 2, 1]);
    expect(index.count).toBe(5);
    const ids = index.shards.flatMap((shard: any) => json(shard.path).map((entry: any) => entry.id));
    expect(ids).toEqual(['a', 'b', 'c', 'd', 'e']);
  });

  test('should zip a shard over the threshold with exactly one json member', async () => {
    writeSource(source, [novel('alpha'), novel('beta')], { zipThreshold: 10 });
    await publishCatalog({ source, out, now: T1 });
    expect(json('index.json').shards[0].path).toMatch(/^shards\/0000-[0-9a-f]{8}\.json\.zip$/);
    expect((await checkCatalog(directorySource(out))).violations).toEqual([]);
  });

  test('should remove a stale shard when the layout changes and keep it only until the index no longer lists it', async () => {
    writeSource(source, [novel('a'), novel('b'), novel('c')], { shardSize: 1 });
    await publishCatalog({ source, out, now: T1 });
    expect(readdirSync(join(out, 'shards'))).toHaveLength(3);
    writeSource(source, [novel('a'), novel('b'), novel('c')], { shardSize: 3 });
    const result = await publishCatalog({ source, out, now: T2 });
    expect(readdirSync(join(out, 'shards'))).toHaveLength(1);
    expect(result.removed).toHaveLength(3);
    expect(result.removed.every((path) => path.startsWith('shards/000') && path !== readdirSync(join(out, 'shards'))[0])).toBe(true);
  });

  test('should keep old chapter files unless asked to prune', async () => {
    writeSource(source, [novel('alpha')]);
    await publishCatalog({ source, out, now: T1 });
    const old = manifestOf('alpha').chapters[1].path;
    write(source, 'alpha/chapters/02-b.md', '---\nid: alpha-b\ntitle: B\n---\nChanged.\n');
    await publishCatalog({ source, out, now: T2 });
    expect(existsSync(join(out, old))).toBe(true);
    await publishCatalog({ source, out, now: T2 + 1000, prune: true });
    expect(existsSync(join(out, old))).toBe(false);
    expect((await checkCatalog(directorySource(out))).violations).toEqual([]);
  });

  test('should drop a removed novel from the listing and delete its directory only when pruning', async () => {
    writeSource(source, [novel('alpha'), novel('beta')]);
    await publishCatalog({ source, out, now: T1 });
    removeDirectory(join(source, 'beta'));
    const result = await publishCatalog({ source, out, now: T2, prune: true });
    expect(json('index.json').count).toBe(1);
    expect(existsSync(join(out, 'novels/beta'))).toBe(false);
    expect(result.changes).toEqual([]);
    expect(json('index.json').updatedAt).toBe('2026-12-05T09:00:00Z');
  });

  test('should only move at forward even when the clock runs behind the previous publish', async () => {
    writeSource(source, [novel('alpha')]);
    await publishCatalog({ source, out, now: T2 });
    write(source, 'alpha/chapters/02-b.md', '---\nid: alpha-b\ntitle: B\n---\nChanged.\n');
    await publishCatalog({ source, out, now: T1 });
    const feed = json('updates.json');
    expect(feed.map((change: any) => change.at)).toEqual(['2026-12-05T09:00:01Z', '2026-12-05T09:00:00Z']);
    expect(json('index.json').updatedAt).toBe('2026-12-05T09:00:01Z');
    expect((await checkCatalog(directorySource(out))).violations).toEqual([]);
  });

  test('should keep exactly the newest 500 changes and carry earlier ones over', async () => {
    writeSource(source, [novel('alpha')]);
    await publishCatalog({ source, out, now: T1 });
    for (let round = 1; round <= LIMITS.publishedUpdates + 3; round += 1) {
      write(source, 'alpha/chapters/02-b.md', `---\nid: alpha-b\ntitle: B\n---\nRound ${round}.\n`);
      await publishCatalog({ source, out, now: T1 + round * 1000 });
    }
    const feed = json('updates.json');
    expect(feed).toHaveLength(LIMITS.publishedUpdates);
    const times = feed.map((change: any) => Date.parse(change.at));
    expect(times).toEqual([...times].sort((left, right) => right - left));
    expect(times[0]).toBe(T1 + (LIMITS.publishedUpdates + 3) * 1000);
    expect(times[LIMITS.publishedUpdates - 1]).toBe(T1 + 4 * 1000);
  });

  test('should refuse to carry over history from an index that is not JSON, and say what to do', async () => {
    writeSource(source, [novel('alpha')]);
    await publishCatalog({ source, out, now: T1 });
    write(out, 'index.json', 'not json');
    expect((await failure(publishCatalog({ source, out, now: T2 }))).code).toBe('publish.invalid_previous');
  });

  test('should republish over a previous tree whose other files are damaged, with warnings', async () => {
    writeSource(source, [novel('alpha')]);
    await publishCatalog({ source, out, now: T1 });
    write(out, 'updates.json', '{}');
    rmSync(join(out, json('index.json').shards[0].path));
    const result = await publishCatalog({ source, out, now: T2 });
    expect(result.warnings.length).toBeGreaterThan(0);
    expect((await checkCatalog(directorySource(out), { strict: true })).violations).toEqual([]);
  });

  test('should recover from a publish that died after the shards and before the index', async () => {
    writeSource(source, [novel('alpha'), novel('beta')]);
    await publishCatalog({ source, out, now: T1 });
    const oldIndex = readFileSync(join(out, 'index.json'));
    write(source, 'beta/chapters/02-b.md', '---\nid: beta-b\ntitle: B\n---\nChanged.\n');
    const dyingAt = (target: (path: string) => boolean) =>
      publishCatalog({
        source,
        out,
        now: T2,
        afterWrite: (path) => {
          if (target(path)) throw new Error('killed');
        },
      });
    await expect(dyingAt((path) => path.startsWith('shards/'))).rejects.toThrow('killed');
    expect(readFileSync(join(out, 'index.json')).equals(oldIndex)).toBe(true);
    expect((await checkCatalog(directorySource(out))).violations).toEqual([]);
    await expect(dyingAt((path) => path === 'updates.json')).rejects.toThrow('killed');
    expect(readFileSync(join(out, 'index.json')).equals(oldIndex)).toBe(true);
    const result = await publishCatalog({ source, out, now: T2 });
    expect(result.changes.map((change) => change.id)).toEqual(['beta']);
    expect((await checkCatalog(directorySource(out), { strict: true })).violations).toEqual([]);
    expect(json('updates.json').map((change: any) => change.id)).toEqual(['beta', 'alpha', 'beta']);
  });

  test('should name shards and manifests by content so a published file is never overwritten', async () => {
    writeSource(source, [novel('alpha')]);
    await publishCatalog({ source, out, now: T1 });
    const before = json('index.json').shards[0].path;
    const manifestPath = shard(0)[0].novel;
    write(source, 'alpha/chapters/02-b.md', '---\nid: alpha-b\ntitle: B\n---\nChanged.\n');
    await publishCatalog({ source, out, now: T2 });
    expect(json('index.json').shards[0].path).not.toBe(before);
    expect(shard(0)[0].novel).not.toBe(manifestPath);
    expect(existsSync(join(out, manifestPath))).toBe(true);
    expect(existsSync(join(out, before))).toBe(false);
  });

  test('should keep a zip shard byte for byte when its content did not change', async () => {
    writeSource(source, [novel('alpha'), novel('beta')], { zipThreshold: 10 });
    await publishCatalog({ source, out, now: T1 });
    const path = json('index.json').shards[0].path;
    const original = readFileSync(join(out, path));
    const rezipped = writeZip('0000.json', readZip(original)[0].data, 'stored');
    expect(rezipped.equals(original)).toBe(false);
    write(out, path, rezipped);
    rewriteIndexShard(path, rezipped);
    const kept = readFileSync(join(out, 'index.json'));
    await publishCatalog({ source, out, now: T2 });
    expect(readFileSync(join(out, path)).equals(rezipped)).toBe(true);
    expect(readFileSync(join(out, 'index.json')).equals(kept)).toBe(true);
  });

  test('should remove stale partial files when a publish starts', async () => {
    writeSource(source, [novel('alpha')]);
    await publishCatalog({ source, out, now: T1 });
    write(out, 'index.json.1.partial', 'x');
    write(out, 'shards/0000-abcd.json.2.partial', 'x');
    write(out, 'novels/alpha/chapters/x.md.3.partial', 'x');
    await publishCatalog({ source, out, now: T2 });
    expect(readdirSync(out).some((name) => name.endsWith('.partial'))).toBe(false);
    expect(readdirSync(join(out, 'shards')).some((name) => name.endsWith('.partial'))).toBe(false);
    expect(existsSync(join(out, 'novels/alpha/chapters/x.md.3.partial'))).toBe(false);
  });

  test('should fail typed on a chapter that is a directory, a FIFO or too large', async () => {
    writeSource(source, [novel('alpha')]);
    mkdirSync(join(source, 'alpha/chapters/03-dir.md'));
    expect((await failure(publishCatalog({ source, out, now: T1 }))).code).toBe('source.invalid');
    rmSync(join(source, 'alpha/chapters/03-dir.md'), { recursive: true });
    execFileSync('mkfifo', [join(source, 'alpha/chapters/03-fifo.md')]);
    expect((await failure(publishCatalog({ source, out, now: T1 }))).code).toBe('source.invalid');
    rmSync(join(source, 'alpha/chapters/03-fifo.md'));
    write(source, 'alpha/chapters/03-big.md', '');
    truncateSync(join(source, 'alpha/chapters/03-big.md'), LIMITS.chapterBytes + 1);
    expect((await failure(publishCatalog({ source, out, now: T1 }))).code).toBe('source.too_large');
  });

  test('should fail typed on an image larger than the limit', async () => {
    writeSource(source, [novel('alpha', undefined, { cover: 'cover.png' })]);
    write(source, 'alpha/cover.png', PNG);
    truncateSync(join(source, 'alpha/cover.png'), LIMITS.imageBytes + 1);
    expect((await failure(publishCatalog({ source, out, now: T1 }))).code).toBe('source.too_large');
  });

  test('should refuse symbolic links for chapters, novel.json and catalog.json', async () => {
    writeSource(source, [novel('alpha')]);
    write(root, 'real.md', '---\nid: z\ntitle: Z\n---\nz\n');
    symlinkSync(join(root, 'real.md'), join(source, 'alpha/chapters/03-link.md'));
    expect((await failure(publishCatalog({ source, out, now: T1 }))).code).toBe('source.invalid');
    rmSync(join(source, 'alpha/chapters/03-link.md'));
    renameSync(join(source, 'alpha/novel.json'), join(root, 'novel-real.json'));
    symlinkSync(join(root, 'novel-real.json'), join(source, 'alpha/novel.json'));
    expect((await failure(publishCatalog({ source, out, now: T1 }))).code).toBe('source.invalid');
    rmSync(join(source, 'alpha/novel.json'));
    renameSync(join(root, 'novel-real.json'), join(source, 'alpha/novel.json'));
    renameSync(join(source, 'catalog.json'), join(root, 'catalog-real.json'));
    symlinkSync(join(root, 'catalog-real.json'), join(source, 'catalog.json'));
    expect((await failure(publishCatalog({ source, out, now: T1 }))).code).toBe('source.invalid');
  });

  test('should refuse ids that differ only in case', async () => {
    writeSource(source, [novel('alpha'), { ...novel('Alpha'), folder: 'other' }]);
    expect((await failure(publishCatalog({ source, out, now: T1 }))).code).toBe('source.duplicate');
    removeDirectory(source);
    writeSource(source, [novel('alpha', [chapter('01-a.md', 'Same', 'A'), chapter('02-b.md', 'same', 'B')])]);
    expect((await failure(publishCatalog({ source, out, now: T1 }))).code).toBe('source.duplicate');
  });

  test('should read a source whose JSON starts with a byte order mark and refuse non-string language or chapter', async () => {
    writeSource(source, [novel('alpha')]);
    write(source, 'alpha/novel.json', '\uFEFF' + JSON.stringify({ id: 'alpha', title: 'T' }));
    await publishCatalog({ source, out, now: T1 });
    write(source, 'alpha/novel.json', JSON.stringify({ id: 'alpha', title: 'T', language: 5 }));
    expect((await failure(publishCatalog({ source, out, now: T2 }))).code).toBe('source.invalid');
    write(source, 'alpha/novel.json', JSON.stringify({ id: 'alpha', title: 'T', cover: 'c.png', images: [{ file: 'c.png', role: 'scene', chapter: 1 }] }));
    expect((await failure(publishCatalog({ source, out, now: T2 }))).code).toBe('source.invalid_image');
  });

  test('should refuse a symbolic link for shards or novels in the output and an output that is a link into the source', async () => {
    writeSource(source, [novel('alpha')]);
    mkdirSync(out);
    mkdirSync(join(root, 'elsewhere'));
    symlinkSync(join(root, 'elsewhere'), join(out, 'novels'));
    expect((await failure(publishCatalog({ source, out, now: T1 }))).code).toBe('publish.unsafe_location');
    rmSync(join(out, 'novels'));
    const link = join(root, 'link');
    symlinkSync(source, link);
    expect((await failure(publishCatalog({ source, out: link, now: T1 }))).code).toBe('publish.unsafe_location');
  });

  test('should prune only unreferenced files under novels and shards', async () => {
    writeSource(source, [novel('alpha')]);
    await publishCatalog({ source, out, now: T1 });
    write(out, 'README.txt', 'mine');
    write(out, 'novels/alpha/chapters/stray.md', 'stray');
    write(out, 'shards/stray.json', '[]');
    await publishCatalog({ source, out, now: T2, prune: true });
    expect(existsSync(join(out, 'README.txt'))).toBe(true);
    expect(existsSync(join(out, 'novels/alpha/chapters/stray.md'))).toBe(false);
    expect(existsSync(join(out, 'shards/stray.json'))).toBe(false);
  });

  test('should refuse an output directory inside the source', async () => {
    writeSource(source, [novel('alpha')]);
    expect((await failure(publishCatalog({ source, out: join(source, 'out'), now: T1 }))).code).toBe('publish.unsafe_location');
  });

  test('should publish an empty catalog', async () => {
    writeSource(source, []);
    await publishCatalog({ source, out, now: T1 });
    expect(json('index.json').count).toBe(0);
    expect(json('updates.json')).toEqual([]);
    expect((await checkCatalog(directorySource(out))).violations).toEqual([]);
  });
});
