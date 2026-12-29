import { createHash } from 'node:crypto';
import { existsSync, lstatSync, readdirSync, readFileSync, realpathSync } from 'node:fs';
import { basename, extname, join, relative, resolve, sep } from 'node:path';

import { CatalogToolError } from './catalog-error';
import type { GalleryFile } from './catalog-types';
import { CHARACTER_ROLES, GALLERY_KINDS, IMAGE_ROLES, KINDS, LIMITS, STATUSES } from './catalog-limits';
import { byteLength, cleanText, countWords, isLanguageTag, isPublishedId } from './catalog-text';
import { GENRES, knownGenre, knownTag } from './vocabulary';

export interface SourceChapter {
  id: string;
  number: number;
  title: string;
  body: Buffer;
  sha256: string;
  words: number;
}

export interface SourceImage {
  id: string;
  role: string;
  chapter?: string;
  extension: string;
  data: Buffer;
  sha256: string;
  file?: string;
  caption?: string;
}

export interface SourceNovel {
  id: string;
  title: string;
  author?: string;
  description?: string;
  genres: string[];
  tags: string[];
  language?: string;
  status?: string;
  kind: string;
  plannedChapters?: number;
  coverImage?: string;
  chapters: SourceChapter[];
  images: SourceImage[];
  gallery: GalleryFile[];
}

export interface SourceCatalog {
  name: string;
  contact: string;
  shardSize?: number;
  zipThreshold?: number;
  novels: SourceNovel[];
  warnings: string[];
}

type Json = Record<string, unknown>;

const IMAGE_EXTENSIONS = new Set(['png', 'jpg', 'jpeg', 'gif', 'webp']);
const CATALOG_KEYS = new Set(['name', 'contact', 'shardSize', 'zipThreshold']);
const NOVEL_KEYS = new Set(['id', 'title', 'author', 'description', 'genres', 'tags', 'language', 'status', 'kind', 'plannedChapters', 'cover', 'images', 'gallery']);
const IMAGE_KEYS = new Set(['file', 'id', 'role', 'chapter', 'caption']);
const GALLERY_KEYS = new Set(['kind', 'role', 'name', 'description', 'firstChapter', 'images']);
const FRONT_MATTER_KEYS = new Set(['id', 'title', 'number']);

const sha256 = (data: Uint8Array): string => createHash('sha256').update(data).digest('hex');
const isRecord = (value: unknown): value is Json => typeof value === 'object' && value !== null && !Array.isArray(value);

function readRegularFile(path: string, maximumBytes: number): Buffer {
  let status;
  try {
    status = lstatSync(path);
  } catch {
    throw new CatalogToolError('source.missing', `${path} does not exist`);
  }
  if (status.isSymbolicLink()) throw new CatalogToolError('source.invalid', `${path} is a symbolic link`);
  if (!status.isFile()) throw new CatalogToolError('source.invalid', `${path} is not a regular file`);
  if (status.size > maximumBytes) throw new CatalogToolError('source.too_large', `${path} is larger than ${maximumBytes} bytes`);
  return readFileSync(path);
}

function readJSONFile(path: string): Json {
  let value: unknown;
  try {
    value = JSON.parse(readRegularFile(path, LIMITS.manifestFileBytes).toString('utf8').replace(/^\uFEFF/, ''));
  } catch (error) {
    if (error instanceof CatalogToolError) throw error;
    throw new CatalogToolError('source.invalid', `${path} is not JSON: ${error instanceof Error ? error.message : String(error)}`);
  }
  if (!isRecord(value)) throw new CatalogToolError('source.invalid', `${path} is not a JSON object`);
  return value;
}

function rejectUnknown(record: Json, known: Set<string>, where: string): void {
  const unknown = Object.keys(record).filter((key) => !known.has(key));
  if (unknown.length > 0) throw new CatalogToolError('source.invalid', `${where} has unknown members: ${unknown.join(', ')}`);
}

function integer(value: unknown, where: string, minimum: number, maximum: number): number {
  if (typeof value !== 'number' || !Number.isInteger(value) || value < minimum || value > maximum) {
    throw new CatalogToolError('source.invalid', `${where} must be an integer from ${minimum} to ${maximum}`);
  }
  return value;
}

function text(
  value: unknown,
  where: string,
  warnings: string[],
  options: { maximumBytes?: number; multiline?: boolean; required?: boolean } = {}
): string | undefined {
  if (value === undefined || value === null) {
    if (options.required) throw new CatalogToolError('source.invalid_text', `${where} is required`);
    return undefined;
  }
  if (typeof value !== 'string' || !value.isWellFormed()) throw new CatalogToolError('source.invalid_text', `${where} must be well-formed text`);
  const cleaned = cleanText(value, options.multiline ?? false);
  if (cleaned === '') throw new CatalogToolError('source.invalid_text', `${where} is empty`);
  if (byteLength(cleaned) > (options.maximumBytes ?? LIMITS.textBytes)) {
    throw new CatalogToolError('source.too_large', `${where} is longer than ${options.maximumBytes ?? LIMITS.textBytes} bytes`);
  }
  if (cleaned !== value) warnings.push(`${where} was normalised (control, invisible or bidirectional characters, edge whitespace or composition)`);
  return cleaned;
}

function identifier(value: unknown, where: string): string {
  if (typeof value !== 'string' || !isPublishedId(value)) {
    throw new CatalogToolError(
      'source.invalid_id',
      `${where} must be 1 to ${LIMITS.publishedIdBytes} characters of A-Z a-z 0-9 . _ ~ - starting with a letter or digit, ` +
        `with any UUID suffix in lower case; got ${JSON.stringify(value)}`
    );
  }
  return value;
}

function oneOf<Value extends string>(value: unknown, allowed: readonly Value[], where: string): Value | undefined {
  if (value === undefined) return undefined;
  if (typeof value !== 'string' || !(allowed as readonly string[]).includes(value)) {
    throw new CatalogToolError('source.invalid', `${where} must be one of ${allowed.join(', ')}`);
  }
  return value as Value;
}

function naturalCompare(left: string, right: string): number {
  const split = (name: string): string[] => name.match(/\d+|\D+/g) ?? [];
  const a = split(left);
  const b = split(right);
  for (let index = 0; index < Math.min(a.length, b.length); index += 1) {
    const numeric = /^\d/.test(a[index]) && /^\d/.test(b[index]);
    if (numeric && Number(a[index]) !== Number(b[index])) return Number(a[index]) - Number(b[index]);
    if (a[index] !== b[index]) return a[index] < b[index] ? -1 : 1;
  }
  return a.length - b.length || (left < right ? -1 : left > right ? 1 : 0);
}

function parseFrontMatter(source: string, file: string): { fields: Record<string, string>; body: string } {
  if (!source.startsWith('---\n')) return { fields: {}, body: source };
  const closing = source.indexOf('\n---\n', 3);
  const end = closing >= 0 ? closing : source.endsWith('\n---') ? source.length - 4 : -1;
  if (end < 0) throw new CatalogToolError('source.invalid_chapter', `${file} opens front matter without closing it`);
  const fields: Record<string, string> = {};
  for (const line of source.slice(4, end).split('\n')) {
    if (line.trim() === '') continue;
    const separator = line.indexOf(':');
    if (separator < 1) throw new CatalogToolError('source.invalid_chapter', `${file} has a front matter line without a key: ${JSON.stringify(line)}`);
    const key = line.slice(0, separator).trim();
    if (!FRONT_MATTER_KEYS.has(key)) throw new CatalogToolError('source.invalid_chapter', `${file} has unknown front matter key ${key}`);
    if (key in fields) throw new CatalogToolError('source.invalid_chapter', `${file} repeats front matter key ${key}`);
    let value = line.slice(separator + 1).trim();
    if (value.startsWith('"')) {
      try {
        value = JSON.parse(value) as string;
      } catch {
        throw new CatalogToolError('source.invalid_chapter', `${file} has an unterminated quoted ${key}`);
      }
    }
    fields[key] = value;
  }
  return { fields, body: source.slice(end + (closing >= 0 ? 5 : 4)) };
}

function normalizeBody(raw: Buffer, file: string): Buffer {
  let source: string;
  try {
    source = new TextDecoder('utf-8', { fatal: true, ignoreBOM: true }).decode(raw);
  } catch {
    throw new CatalogToolError('source.invalid_chapter', `${file} is not UTF-8`);
  }
  return Buffer.from(source.replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n'), 'utf8');
}

function readChapters(directory: string, novel: string, warnings: string[]): SourceChapter[] {
  const folder = join(directory, 'chapters');
  if (!existsSync(folder)) throw new CatalogToolError('source.invalid_chapter', `${novel} has no chapters folder`);
  if (lstatSync(folder).isSymbolicLink()) throw new CatalogToolError('source.invalid', `${novel}/chapters is a symbolic link`);
  const names = readdirSync(folder).filter((name) => !name.startsWith('.'));
  for (const name of names.filter((candidate) => !candidate.endsWith('.md'))) warnings.push(`${novel}/chapters/${name} is not Markdown and is ignored`);
  const files = names.filter((name) => name.endsWith('.md')).sort(naturalCompare);
  const chapters: SourceChapter[] = [];
  for (const [position, name] of files.entries()) {
    const where = `${novel}/chapters/${name}`;
    const { fields, body: rawBody } = parseFrontMatter(normalizeBody(readRegularFile(join(folder, name), LIMITS.chapterBytes), where).toString('utf8'), where);
    const trimmed = rawBody.replace(/^\n+/, '').replace(/\s+$/, '');
    if (trimmed === '') throw new CatalogToolError('source.invalid_chapter', `${where} has no text`);
    if (/[\u0000-\u0008\u000b-\u001f\u007f]/.test(trimmed) || !trimmed.isWellFormed()) {
      throw new CatalogToolError('source.invalid_chapter', `${where} has control characters`);
    }
    const body = Buffer.from(trimmed + '\n', 'utf8');
    if (body.length > LIMITS.chapterBytes) throw new CatalogToolError('source.too_large', `${where} is larger than ${LIMITS.chapterBytes} bytes`);
    const derived = name.replace(/\.md$/, '').replace(/^\d+[-_. ]*/, '');
    const id = identifier(fields.id ?? derived, `${where} id`);
    const heading = /^# +(.+)$/m.exec(trimmed)?.[1];
    const title = text(fields.title ?? heading, `${where} title`, warnings, { required: true }) as string;
    const number =
      fields.number === undefined
        ? position + 1
        : integer(/^\d+$/.test(fields.number) ? Number(fields.number) : Number.NaN, `${where} number`, 0, LIMITS.chapterNumber);
    chapters.push({ id, number, title, body, sha256: sha256(body), words: countWords(trimmed) });
  }
  if (chapters.length > LIMITS.chaptersPerNovel) throw new CatalogToolError('source.too_large', `${novel} has more than ${LIMITS.chaptersPerNovel} chapters`);
  for (const [field, label] of [['id', 'chapter id'] as const, ['number', 'chapter number'] as const]) {
    const seen = new Set<string | number>();
    for (const chapter of chapters) {
      const key = typeof chapter[field] === 'string' ? (chapter[field] as string).toLowerCase() : chapter[field];
      if (seen.has(key)) throw new CatalogToolError('source.duplicate', `${novel} has two chapters with the same ${label} ${chapter[field]} (ids are compared without case)`);
      seen.add(key);
    }
  }
  return chapters;
}

function imageMatchesExtension(data: Buffer, extension: string): boolean {
  switch (extension) {
    case 'png':
      return data.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]));
    case 'jpg':
    case 'jpeg':
      return data[0] === 0xff && data[1] === 0xd8 && data[2] === 0xff;
    case 'gif':
      return data.subarray(0, 4).toString('latin1') === 'GIF8';
    default:
      return data.subarray(0, 4).toString('latin1') === 'RIFF' && data.subarray(8, 12).toString('latin1') === 'WEBP';
  }
}

function readImage(directory: string, novel: string, file: unknown, id: string, role: string, chapter: string | undefined): SourceImage {
  const where = `${novel} image ${id}`;
  if (typeof file !== 'string' || file === '') throw new CatalogToolError('source.invalid_image', `${where} names no file`);
  const location = resolve(directory, file);
  if (!existsSync(location)) throw new CatalogToolError('source.invalid_image', `${where}: ${file} does not exist`);
  const root = realpathSync(directory);
  const real = realpathSync(location);
  if (!real.startsWith(root + sep)) throw new CatalogToolError('source.invalid_image', `${where}: ${file} is outside the novel's folder`);
  const status = lstatSync(real);
  if (!status.isFile()) throw new CatalogToolError('source.invalid_image', `${where}: ${file} is not a regular file`);
  if (status.size > LIMITS.imageBytes) throw new CatalogToolError('source.too_large', `${where} is larger than ${LIMITS.imageBytes} bytes`);
  const extension = extname(file).slice(1).toLowerCase();
  if (!IMAGE_EXTENSIONS.has(extension)) throw new CatalogToolError('source.invalid_image', `${where}: ${basename(file)} is not a png, jpg, gif or webp file`);
  const data = readFileSync(real);
  if (data.length > LIMITS.imageBytes) throw new CatalogToolError('source.too_large', `${where} is larger than ${LIMITS.imageBytes} bytes`);
  if (!imageMatchesExtension(data, extension)) throw new CatalogToolError('source.invalid_image', `${where}: the bytes of ${file} are not ${extension}`);
  return { id, role, chapter, extension, data, sha256: sha256(data) };
}

function readGallery(value: unknown, novel: string, imageIds: Set<string>, chapterIds: Set<string>, warnings: string[]): GalleryFile[] {
  if (value === undefined) return [];
  if (!Array.isArray(value)) throw new CatalogToolError('source.invalid', `${novel} gallery must be a list`);
  const gallery = value.map((item, index): GalleryFile => {
    const where = `${novel} gallery entry ${index + 1}`;
    if (!isRecord(item)) throw new CatalogToolError('source.invalid', `${where} is not an object`);
    rejectUnknown(item, GALLERY_KEYS, where);
    const kind = oneOf(item.kind, GALLERY_KINDS, `${where} kind`);
    if (kind === undefined) throw new CatalogToolError('source.invalid', `${where} has no kind`);
    const role = oneOf(item.role, CHARACTER_ROLES, `${where} role`);
    if (role !== undefined && kind !== 'character') throw new CatalogToolError('source.invalid', `${where} has a role but is not a character`);
    const name = text(item.name, `${where} name`, warnings, { required: true }) as string;
    const description = text(item.description, `${where} description`, warnings, { maximumBytes: LIMITS.descriptionBytes, multiline: true });
    const firstChapter = item.firstChapter;
    if (firstChapter !== undefined && (typeof firstChapter !== 'string' || !chapterIds.has(firstChapter))) {
      throw new CatalogToolError('source.invalid', `${where} firstChapter names a chapter that does not exist`);
    }
    const images = item.images;
    if (!Array.isArray(images) || images.length === 0) throw new CatalogToolError('source.invalid', `${where} lists no images`);
    for (const id of images) {
      if (typeof id !== 'string' || !imageIds.has(id)) throw new CatalogToolError('source.invalid_image', `${where} names the image ${JSON.stringify(id)}, which is not listed`);
    }
    return { kind, role, name, description, firstChapter, images: images as string[] };
  });
  if (gallery.reduce((sum, entry) => sum + entry.images.length, 0) > LIMITS.imagesPerNovel) {
    throw new CatalogToolError('source.too_large', `${novel} gallery names more than ${LIMITS.imagesPerNovel} images`);
  }
  return gallery;
}

/** The path is published only when a chapter names the image by it, so novels without placed images keep their revision. */
function namedPath(file: string, chapters: SourceChapter[]): string | undefined {
  const path = file.replace(/^(?:\.\/)+/, '');
  return chapters.some((chapter) => chapter.body.includes(path)) && byteLength(path) <= LIMITS.pathBytes ? path : undefined;
}

function readLabels(raw: unknown, where: string, label: 'genre' | 'tag', maximum: number, warnings: string[]): string[] {
  const list = raw ?? [];
  if (!Array.isArray(list) || list.length > maximum) throw new CatalogToolError('source.invalid', `${where} ${label}s must be a list of at most ${maximum}`);
  const labels = list.map((item, index) => text(item, `${where} ${label} ${index + 1}`, warnings, { maximumBytes: LIMITS.tagBytes, required: true }) as string);
  if (new Set(labels).size !== labels.length) throw new CatalogToolError('source.duplicate', `${where} lists a ${label} twice`);
  return labels;
}

function published(name: string, known: string, where: string, warnings: string[]): string {
  if (known !== name) warnings.push(`${where} is published as ${JSON.stringify(known)} instead of ${JSON.stringify(name)}`);
  return known;
}

function readGenres(raw: unknown, where: string, warnings: string[]): string[] {
  const genres = readLabels(raw, where, 'genre', LIMITS.genres, warnings).map((name) => {
    const known = knownGenre(name);
    if (known === undefined) {
      const hint = knownTag(name) === undefined ? '' : '; it is a tag, so list it under tags';
      throw new CatalogToolError('source.unknown_genre', `${where} has the genre ${JSON.stringify(name)}, which must be one of ${GENRES.join(', ')}${hint}`);
    }
    return published(name, known, `${where} genre`, warnings);
  });
  return [...new Set(genres)];
}

function readTags(raw: unknown, where: string, warnings: string[]): string[] {
  const tags = readLabels(raw, where, 'tag', LIMITS.tags, warnings).map((name) => {
    const known = knownTag(name);
    if (known !== undefined) return published(name, known, `${where} tag`, warnings);
    const hint = knownGenre(name) === undefined ? 'is not in tags.json and is published as a new tag' : 'names a genre, which belongs under genres';
    warnings.push(`${where} tag ${JSON.stringify(name)} ${hint}`);
    return name;
  });
  return [...new Map(tags.map((tag) => [tag.toLowerCase(), tag])).values()];
}

function readNovel(directory: string, warnings: string[]): SourceNovel {
  const folder = relative(resolve(directory, '..'), directory);
  const meta = readJSONFile(join(directory, 'novel.json'));
  rejectUnknown(meta, NOVEL_KEYS, `${folder}/novel.json`);
  const id = identifier(meta.id, `${folder}/novel.json id`);
  const where = id;
  const title = text(meta.title, `${where} title`, warnings, { required: true }) as string;
  const author = text(meta.author, `${where} author`, warnings);
  const description = text(meta.description, `${where} description`, warnings, { maximumBytes: LIMITS.descriptionBytes, multiline: true });
  const language = meta.language;
  if (language !== undefined && (typeof language !== 'string' || !isLanguageTag(language))) {
    throw new CatalogToolError('source.invalid', `${where} language must be letters, digits and hyphens, at most ${LIMITS.languageBytes} bytes`);
  }
  const genres = readGenres(meta.genres, where, warnings);
  const tags = readTags(meta.tags, where, warnings);
  const status = oneOf(meta.status, STATUSES, `${where} status`);
  const kind = oneOf(meta.kind, KINDS, `${where} kind`) ?? 'text';
  const plannedChapters = meta.plannedChapters === undefined ? undefined : integer(meta.plannedChapters, `${where} plannedChapters`, 0, LIMITS.chaptersPerNovel);

  const chapters = readChapters(directory, where, warnings);
  if (plannedChapters !== undefined && plannedChapters < chapters.length) warnings.push(`${where} plans ${plannedChapters} chapters but has ${chapters.length}`);
  const chapterIds = new Set(chapters.map((chapter) => chapter.id));

  const images: SourceImage[] = [];
  let coverImage: string | undefined;
  if (meta.cover !== undefined) {
    images.push(readImage(directory, where, meta.cover, 'cover', 'cover', undefined));
    coverImage = 'cover';
  }
  const listed = meta.images ?? [];
  if (!Array.isArray(listed)) throw new CatalogToolError('source.invalid', `${where} images must be a list`);
  for (const [index, item] of listed.entries()) {
    if (!isRecord(item)) throw new CatalogToolError('source.invalid_image', `${where} image ${index + 1} is not an object`);
    rejectUnknown(item, IMAGE_KEYS, `${where} image ${index + 1}`);
    const role = oneOf(item.role, IMAGE_ROLES, `${where} image ${index + 1} role`);
    if (role === undefined) throw new CatalogToolError('source.invalid_image', `${where} image ${index + 1} has no role`);
    const file = typeof item.file === 'string' ? item.file : '';
    const imageId = item.id === undefined ? basename(file, extname(file)) : identifier(item.id, `${where} image ${index + 1} id`);
    if (!isPublishedId(imageId)) throw new CatalogToolError('source.invalid_id', `${where} image ${index + 1} needs an id of unreserved characters`);
    const chapter = item.chapter;
    if (chapter !== undefined && (typeof chapter !== 'string' || !chapterIds.has(chapter))) {
      throw new CatalogToolError('source.invalid_image', `${where} image ${imageId} names a chapter that does not exist`);
    }
    const caption = text(item.caption, `${where} image ${imageId} caption`, warnings);
    images.push({ ...readImage(directory, where, file, imageId, role, chapter), file: namedPath(file, chapters), caption });
    if (coverImage === undefined && role === 'cover') coverImage = imageId;
  }
  if (new Set(images.map((image) => image.id.toLowerCase())).size !== images.length) throw new CatalogToolError('source.duplicate', `${where} has two images with the same id`);
  if (images.length > LIMITS.imagesPerNovel) throw new CatalogToolError('source.too_large', `${where} has more than ${LIMITS.imagesPerNovel} images`);
  const gallery = readGallery(meta.gallery, where, new Set(images.map((image) => image.id)), chapterIds, warnings);
  images.sort((left, right) => (left.id < right.id ? -1 : left.id > right.id ? 1 : 0));

  return { id, title, author, description, genres, tags, language, status, kind, plannedChapters, coverImage, chapters, images, gallery };
}

export function readSource(source: string): SourceCatalog {
  const root = resolve(source);
  if (!existsSync(root) || !lstatSync(realpathSync(root)).isDirectory()) throw new CatalogToolError('source.missing', `${source} is not a directory`);
  const config = readJSONFile(join(root, 'catalog.json'));
  rejectUnknown(config, CATALOG_KEYS, 'catalog.json');
  const warnings: string[] = [];
  const name = text(config.name, 'catalog.json name', warnings, { required: true }) as string;
  const contact = text(config.contact, 'catalog.json contact', warnings, { required: true }) as string;
  const shardSize = config.shardSize === undefined ? undefined : integer(config.shardSize, 'catalog.json shardSize', 1, LIMITS.entriesPerShard);
  const zipThreshold = config.zipThreshold === undefined ? undefined : integer(config.zipThreshold, 'catalog.json zipThreshold', 0, LIMITS.shardBytes);

  const folders = readdirSync(root, { withFileTypes: true })
    .filter((entry) => entry.isDirectory() && !entry.name.startsWith('.'))
    .map((entry) => entry.name)
    .sort();
  const novels = folders.map((folder) => readNovel(join(root, folder), warnings));
  const seen = new Set<string>();
  for (const novel of novels) {
    if (seen.has(novel.id.toLowerCase())) throw new CatalogToolError('source.duplicate', `two novels have the id ${novel.id} (ids are compared without case)`);
    seen.add(novel.id.toLowerCase());
  }
  if (novels.length > LIMITS.catalogEntries) throw new CatalogToolError('source.too_large', `more than ${LIMITS.catalogEntries} novels`);
  return { name, contact, shardSize, zipThreshold, novels, warnings };
}
