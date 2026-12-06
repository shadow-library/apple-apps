import { LIMITS } from './catalog-limits';

const UUID_SUFFIX = /(?:^|-)([0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12})$/;
const PUBLISHED_ID = /^[A-Za-z0-9][A-Za-z0-9._~-]*$/;
const INSTANT = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(\.\d{1,9})?Z$/;
const UNRESERVED_PATH = /^[A-Za-z0-9._~/-]+$/;

export const byteLength = (text: string): number => Buffer.byteLength(text, 'utf8');

const isInvisible = (point: number): boolean =>
  point === 0x061c ||
  (point >= 0x200b && point <= 0x200f) ||
  point === 0x2028 ||
  point === 0x2029 ||
  (point >= 0x202a && point <= 0x202e) ||
  (point >= 0x2066 && point <= 0x2069) ||
  point === 0xfeff;

const isControl = (point: number): boolean => point <= 0x1f || (point >= 0x7f && point <= 0x9f);

export function cleanText(raw: string, multiline = false): string {
  let text = '';
  for (const character of raw.normalize('NFC')) {
    const point = character.codePointAt(0) ?? 0;
    if (isInvisible(point)) continue;
    if (!isControl(point)) {
      text += character;
      continue;
    }
    if (character === '\n' || character === '\t') text += multiline ? character : ' ';
  }
  return text.trim();
}

export const isClean = (text: string, multiline = false): boolean => text.isWellFormed() && cleanText(text, multiline) === text;

export function isCatalogPath(text: string): boolean {
  if (byteLength(text) < 1 || byteLength(text) > LIMITS.pathBytes || !UNRESERVED_PATH.test(text)) return false;
  return text.split('/').every((segment) => segment !== '' && segment !== '.' && segment !== '..');
}

export const isDigest = (text: string): boolean => /^[0-9a-f]{64}$/.test(text);

export const isLanguageTag = (text: string): boolean => /^[A-Za-z0-9-]+$/.test(text) && byteLength(text) <= LIMITS.languageBytes;

export const isRevision = (text: string): boolean => /^[\x21-\x7e]+$/.test(text) && byteLength(text) <= LIMITS.revisionBytes;

export function isPublishedId(text: string): boolean {
  if (!PUBLISHED_ID.test(text) || byteLength(text) > LIMITS.publishedIdBytes) return false;
  const uuid = UUID_SUFFIX.exec(text)?.[1];
  return uuid === undefined || uuid === uuid.toLowerCase();
}

export function isClientIdentifier(text: string): boolean {
  if (byteLength(text) < 1 || byteLength(text) > LIMITS.identifierBytes || !text.isWellFormed() || text.normalize('NFC') !== text) return false;
  for (const character of text) if (isControl(character.codePointAt(0) ?? 0)) return false;
  return true;
}

export function isCanonicalNovelId(text: string): boolean {
  if (!isClientIdentifier(text)) return false;
  const uuid = UUID_SUFFIX.exec(text)?.[1];
  return uuid === undefined || uuid === uuid.toLowerCase();
}

export function parseInstant(text: string): number | undefined {
  const match = INSTANT.exec(text);
  if (!match) return undefined;
  const [, year, month, day, hour, minute, second] = match.map(Number);
  if (month < 1 || month > 12 || day < 1 || day > 31 || hour > 23 || minute > 59 || second > 59) return undefined;
  const millis = Date.parse(text);
  if (Number.isNaN(millis) || new Date(millis).getUTCFullYear() !== year || new Date(millis).getUTCDate() !== day) return undefined;
  return millis;
}

export const formatInstant = (millis: number): string => new Date(Math.floor(millis / 1_000) * 1_000).toISOString().replace('.000Z', 'Z');

const WORD = /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]|[\p{L}\p{N}]+(?:['’-][\p{L}\p{N}]+)*/gu;

export const countWords = (text: string): number => text.match(WORD)?.length ?? 0;
