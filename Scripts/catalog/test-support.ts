import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';

export interface TestChapter {
  file: string;
  text: string;
}

export interface TestNovel {
  folder: string;
  meta: Record<string, unknown>;
  chapters: TestChapter[];
}

export const temporaryDirectory = (): string => mkdtempSync(join(tmpdir(), 'catalog-test-'));

export const removeDirectory = (path: string): void => rmSync(path, { recursive: true, force: true });

export function write(root: string, path: string, content: string | Buffer): void {
  const location = join(root, path);
  mkdirSync(dirname(location), { recursive: true });
  writeFileSync(location, content);
}

export function chapter(file: string, id: string, title: string, body = `${title}. A short paragraph of text.`): TestChapter {
  return { file, text: `---\nid: ${id}\ntitle: ${title}\n---\n${body}\n` };
}

export function novel(
  id: string,
  chapters: TestChapter[] = [chapter('01-a.md', `${id}-a`, 'A'), chapter('02-b.md', `${id}-b`, 'B')],
  meta: Record<string, unknown> = {}
): TestNovel {
  return { folder: id, meta: { id, title: `Title of ${id}`, language: 'en', status: 'ongoing', ...meta }, chapters };
}

export function writeSource(root: string, novels: TestNovel[], config: Record<string, unknown> = {}): void {
  write(root, 'catalog.json', JSON.stringify({ name: 'Test Catalog', contact: 'test@example.org', ...config }));
  for (const item of novels) {
    write(root, `${item.folder}/novel.json`, JSON.stringify(item.meta));
    for (const part of item.chapters) write(root, `${item.folder}/chapters/${part.file}`, part.text);
  }
}

export const PNG = Buffer.from('89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c4890000000d49444154789c6360000002000001e221bc330000000049454e44ae426082', 'hex');
