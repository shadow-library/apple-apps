import { afterEach, describe, expect, test } from 'bun:test';
import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';

import { generateSampleSites } from '../../Packages/ReaderKit/Fixtures/catalog/generate';
import { checkCatalog, directorySource } from './check-catalog';
import { readZip } from './zip';
import { removeDirectory, temporaryDirectory } from './test-support';

const FIXTURES = join(import.meta.dir, '../../Packages/ReaderKit/Fixtures/catalog');

function content(path: string, data: Buffer): string {
  if (path.endsWith('.zip')) return readZip(data)[0].data.toString('base64');
  if (path !== 'index.json') return data.toString('base64');
  const index = JSON.parse(data.toString('utf8'));
  for (const shard of index.shards) if (shard.path.endsWith('.zip')) Object.assign(shard, { bytes: 0, sha256: '' });
  return JSON.stringify(index);
}

function listing(directory: string, prefix = ''): Record<string, string> {
  const files: Record<string, string> = {};
  for (const entry of readdirSync(join(directory, prefix), { withFileTypes: true })) {
    const path = prefix === '' ? entry.name : `${prefix}/${entry.name}`;
    if (entry.isDirectory()) Object.assign(files, listing(directory, path));
    else files[path] = content(path, readFileSync(join(directory, path)));
  }
  return files;
}

let scratch: string | undefined;

afterEach(() => {
  if (scratch) removeDirectory(scratch);
  scratch = undefined;
});

describe('sample sites', () => {
  test('should conform to the contract', async () => {
    for (const site of ['site-v1', 'site-v2']) expect((await checkCatalog(directorySource(join(FIXTURES, site)))).violations).toEqual([]);
    const second = await checkCatalog(directorySource(join(FIXTURES, 'site-v2')), { previous: directorySource(join(FIXTURES, 'site-v1')) });
    expect(second.violations).toEqual([]);
  });

  test('should be exactly what the generator writes', async () => {
    scratch = temporaryDirectory();
    for (const name of ['source']) await Bun.$`cp -R ${join(FIXTURES, name)} ${join(scratch, name)}`.quiet();
    await generateSampleSites(scratch);
    for (const site of ['site-v1', 'site-v2']) expect(listing(join(scratch, site))).toEqual(listing(join(FIXTURES, site)));
  });
});
