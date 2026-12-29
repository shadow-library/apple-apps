import { afterEach, beforeEach, describe, expect, test } from 'bun:test';
import { createHash } from 'node:crypto';
import { readFileSync, rmSync } from 'node:fs';
import { join } from 'node:path';

import { publishCatalog } from './build-catalog';
import { canonicalJSON, formatJSON } from './canonical-json';
import { checkCatalog, directorySource } from './check-catalog';
import { run } from './publish-catalog';
import { novel, removeDirectory, temporaryDirectory, write, writeSource } from './test-support';
import { readZip, writeZip } from './zip';

const T1 = Date.parse('2026-12-01T09:00:00Z');

let root: string;
let out: string;

beforeEach(async () => {
  root = temporaryDirectory();
  out = join(root, 'out');
  writeSource(join(root, 'source'), [novel('alpha'), novel('beta')]);
  await publishCatalog({ source: join(root, 'source'), out, now: T1 });
});

afterEach(() => removeDirectory(root));

const json = (path: string): any => JSON.parse(readFileSync(join(out, path), 'utf8'));
const shardPath = (): string => json('index.json').shards[0].path;
const shard = (_number: number): any[] => json(shardPath());
const manifestPath = (id: string): string => shard(0).find((entry) => entry.id === id).novel;
const manifestOf = (id: string): any => json(shard(0).find((entry) => entry.id === id).novel);
const rules = async (): Promise<string[]> => (await checkCatalog(directorySource(out))).violations.map((violation) => violation.rule);

function rewrite(path: string, change: (value: any) => void): void {
  const value = json(path);
  change(value);
  write(out, path, formatJSON(value));
}

function reindex(): void {
  rewrite('index.json', (index) => {
    const data = readFileSync(join(out, index.shards[0].path));
    index.shards[0].bytes = data.length;
    index.shards[0].sha256 = createHash('sha256').update(data).digest('hex');
  });
}

describe('checkCatalog', () => {
  test('should accept a published tree', async () => {
    expect(await rules()).toEqual([]);
  });

  test('should report a gallery that names an unlisted image or chapter, and ignore members it does not know', async () => {
    const path = manifestPath('alpha');
    rewrite(path, (manifest) => {
      manifest.narrator = 'x';
      manifest.gallery = [{ kind: 'vehicle', name: 'The Skiff', firstChapter: 'nowhere', images: ['gone'], role: 'rival', future: 1 }];
    });
    expect(await rules()).toEqual(['gallery.chapter', 'gallery.image']);
  });

  test('should verify the wiki a novel names', async () => {
    const name = (text: string): void => {
      write(out, 'novels/wiki.json', text);
      rewrite(manifestPath('alpha'), (manifest) => {
        manifest.wiki = { path: 'novels/wiki.json', bytes: Buffer.byteLength(text), sha256: createHash('sha256').update(text).digest('hex') };
      });
    };
    name('{"format":1,"entries":[]}');
    expect(await rules()).toEqual([]);
    name('{"format":2,"entries":[]}');
    expect(await rules()).toEqual(['wiki.format']);
    rewrite(manifestPath('alpha'), (manifest) => (manifest.wiki = {}));
    expect(await rules()).toContain('manifest.wiki');
  });

  test('should report a missing index', async () => {
    rmSync(join(out, 'index.json'));
    expect(await rules()).toEqual(['file.missing']);
  });

  test('should report a wrong format, version and count', async () => {
    rewrite('index.json', (index) => {
      index.format = 'other';
      index.version = 2;
      index.count = 99;
    });
    expect(await rules()).toEqual(['index.format', 'index.version', 'index.count']);
  });

  test('should report a shard whose bytes or hash differ from the index', async () => {
    write(out, shardPath(), '[]\n');
    expect(await rules()).toEqual(expect.arrayContaining(['shard.bytes', 'shard.sha256', 'shard.count']));
  });

  test('should report a shard that is an object instead of a bare array', async () => {
    write(out, shardPath(), '{"entries":[]}');
    reindex();
    expect(await rules()).toContain('shard.shape');
  });

  test('should report a novel listed twice in a shard', async () => {
    const entries = shard(0);
    write(out, shardPath(), formatJSON([entries[0], entries[0]]));
    rewrite('index.json', (index) => {
      index.shards[0].count = 2;
      index.count = 2;
    });
    reindex();
    expect(await rules()).toContain('shard.duplicate');
  });

  test('should report a zipped shard with two members', async () => {
    const json2 = Buffer.from('[]\n');
    const first = writeZip('a.json', json2);
    const data = Buffer.concat([first]);
    rewrite('index.json', (index) => {
      index.shards[0].path = 'shards/0000.json.zip';
    });
    write(out, 'shards/0000.json.zip', data);
    reindex();
    expect(await rules()).toContain('shard.count');
    expect(readZip(data)).toHaveLength(1);
  });

  test('should report a zipped shard whose member is a symbolic link', async () => {
    const data = writeZip('a.json', Buffer.from('[]\n'));
    const link = Buffer.from(data);
    const central = link.indexOf(Buffer.from([0x50, 0x4b, 0x01, 0x02]));
    link.writeUInt16LE(3 << 8 | 20, central + 4);
    link.writeUInt32LE((0xa1ff << 16) >>> 0, central + 38);
    rewrite('index.json', (index) => {
      index.shards[0].path = 'shards/0000.json.zip';
    });
    write(out, 'shards/0000.json.zip', link);
    reindex();
    expect(await rules()).toContain('shard.zip');
    expect(readZip(link)[0].isSymbolicLink).toBe(true);
  });

  test('should report a shard zip that is not a zip', async () => {
    rewrite('index.json', (index) => {
      index.shards[0].path = 'shards/0000.json.zip';
    });
    write(out, 'shards/0000.json.zip', 'plain text');
    reindex();
    expect(await rules()).toContain('shard.zip');
  });

  test('should report unsafe paths', async () => {
    for (const path of ['../x.json', 'a b/novel.json', 'novels//x', '/abs', 'a/./b', 'café/novel.json', `${'a/'.repeat(300)}x`]) {
      rewrite(shardPath(), (entries) => {
        entries[0].novel = path;
      });
      reindex();
      expect(await rules()).toContain('path.unsafe');
    }
  });

  test('should report a tampered chapter file', async () => {
    const manifest = manifestOf('alpha');
    write(out, manifest.chapters[0].path, 'tampered');
    expect(await rules()).toEqual(expect.arrayContaining(['file.bytes', 'file.sha256']));
  });

  test('should report a missing chapter file', async () => {
    rmSync(join(out, manifestOf('alpha').chapters[0].path));
    expect(await rules()).toEqual(['file.missing']);
  });

  test('should report a manifest of another novel or revision', async () => {
    rewrite(manifestPath('alpha'), (manifest) => {
      manifest.id = 'beta';
      manifest.revision = 'other';
    });
    expect(await rules()).toEqual(['manifest.id', 'manifest.revision']);
  });

  test('should report a duplicate chapter id and a count mismatch', async () => {
    rewrite(manifestPath('alpha'), (manifest) => {
      manifest.chapters[1].id = manifest.chapters[0].id;
    });
    expect(await rules()).toContain('chapter.duplicate');
    rewrite(manifestPath('alpha'), (manifest) => {
      manifest.chapters.pop();
    });
    expect(await rules()).toContain('manifest.chapters');
  });

  test('should report invisible or control characters in text', async () => {
    rewrite(shardPath(), (entries) => {
      entries[0].title = 'Bad‮title';
      entries[0].description = 'tab\there\u0007';
    });
    reindex();
    expect(await rules()).toEqual(['text.invalid', 'text.invalid']);
  });

  test('should report updates that are not an array, too many, or in the future', async () => {
    write(out, 'updates.json', '{}');
    expect(await rules()).toContain('updates.shape');
    const change = { id: 'alpha', revision: manifestOf('alpha').revision, chapters: 2, at: '2026-12-01T09:00:00Z' };
    write(out, 'updates.json', formatJSON(Array.from({ length: 501 }, () => change)));
    expect(await rules()).toEqual([]);
    expect((await checkCatalog(directorySource(out), { strict: true })).violations.map((violation) => violation.rule)).toContain('updates.limits');
    write(out, 'updates.json', formatJSON(Array.from({ length: 2001 }, () => change)));
    expect(await rules()).toContain('updates.limits');
    write(out, 'updates.json', formatJSON([{ ...change, at: '2027-01-01T00:00:00Z' }]));
    expect(await rules()).toContain('at.future');
  });

  test('should report a feed that names a stale revision of a listed novel', async () => {
    write(out, 'updates.json', formatJSON([{ id: 'alpha', revision: 'old', chapters: 2, at: '2026-12-01T09:00:00Z' }]));
    expect(await rules()).toContain('updates.stale');
  });

  test('should report an unparseable or offset instant', async () => {
    rewrite('index.json', (index) => {
      index.updatedAt = '2026-12-01T09:00:00+02:00';
    });
    expect(await rules()).toContain('instant.invalid');
  });

  test('should compare against a previous tree for at moving backwards and dropped changes', async () => {
    const previous = join(root, 'previous');
    await publishCatalog({ source: join(root, 'source'), out: previous, now: T1 });
    const original = json('updates.json');
    write(out, 'updates.json', formatJSON(original.slice(0, 1)));
    const result = await checkCatalog(directorySource(out), { previous: directorySource(previous) });
    expect(result.violations.map((violation) => violation.rule)).toEqual(['updates.dropped']);
    rewrite('index.json', (index) => {
      index.updatedAt = '2026-11-01T00:00:00Z';
    });
    expect((await checkCatalog(directorySource(out), { previous: directorySource(previous) })).violations.map((violation) => violation.rule)).toContain('at.backwards');
  });
});

describe('command line', () => {
  const capture = async (args: string[]): Promise<{ code: number; log: string[]; warn: string[] }> => {
    const log: string[] = [];
    const warn: string[] = [];
    const code = await run(args, (line) => log.push(line), (line) => warn.push(line));
    return { code, log, warn };
  };

  test('should exit 0 for a conforming tree and 1 for a broken one', async () => {
    expect((await capture(['check', out])).code).toBe(0);
    write(out, 'updates.json', '{}');
    const broken = await capture(['check', out]);
    expect(broken.code).toBe(1);
    expect(broken.warn.join('\n')).toContain('updates.shape');
  });

  test('should exit 2 on wrong usage', async () => {
    expect((await capture([])).code).toBe(2);
    expect((await capture(['publish'])).code).toBe(2);
    expect((await capture(['check'])).code).toBe(2);
    expect((await capture(['frobnicate'])).code).toBe(2);
    expect((await capture(['publish', '--source', 'a', '--out', 'b', '--now', 'soon'])).code).toBe(2);
    expect((await capture(['publish', '--bogus'])).code).toBe(2);
  });

  test('should reject options a command ignores', async () => {
    expect((await capture(['check', out, '--prune'])).code).toBe(2);
    expect((await capture(['check', out, '--now', '2026-12-01T09:00:00Z'])).code).toBe(2);
    expect((await capture(['publish', '--source', 'a', '--out', 'b', '--previous', 'c'])).code).toBe(2);
    expect((await capture(['publish', '--source', 'a', '--out', 'b', '--strict'])).code).toBe(2);
  });

  test('should map a file system failure to a typed non-zero exit', async () => {
    write(root, 'blocker', 'a file');
    const result = await capture(['publish', '--source', join(root, 'source'), '--out', join(root, 'blocker/out'), '--now', '2026-12-01T09:00:00Z']);
    expect(result.code).toBe(1);
    expect(result.warn[0]).toContain('publish.io');
  });

  test('should exit 1 with the error code when the source is invalid', async () => {
    const result = await capture(['publish', '--source', join(root, 'nowhere'), '--out', join(root, 'x'), '--now', '2026-12-01T09:00:00Z']);
    expect(result.code).toBe(1);
    expect(result.warn[0]).toContain('source.missing');
  });

  test('should publish from the command line with a fixed clock', async () => {
    const result = await capture(['publish', '--source', join(root, 'source'), '--out', join(root, 'cli'), '--now', '2026-12-01T09:00:00Z']);
    expect(result.code).toBe(0);
    expect(canonicalJSON(JSON.parse(readFileSync(join(root, 'cli/index.json'), 'utf8')))).toBe(canonicalJSON(json('index.json')));
  });
});
