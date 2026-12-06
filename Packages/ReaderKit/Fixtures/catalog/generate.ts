import { cpSync, rmSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

import { publishCatalog } from '../../../../Scripts/catalog/build-catalog';

const FIRST_RUN = Date.parse('2026-12-01T09:00:00Z');
const SECOND_RUN = Date.parse('2026-12-05T09:00:00Z');

export async function generateSampleSites(root = dirname(fileURLToPath(import.meta.url))): Promise<void> {
  const first = join(root, 'site-v1');
  const second = join(root, 'site-v2');
  rmSync(first, { recursive: true, force: true });
  rmSync(second, { recursive: true, force: true });
  await publishCatalog({ source: join(root, 'source/v1'), out: first, now: FIRST_RUN });
  cpSync(first, second, { recursive: true });
  await publishCatalog({ source: join(root, 'source/v2'), out: second, now: SECOND_RUN, prune: true });
}

if (import.meta.main) await generateSampleSites();
