export const LIMITS = {
  indexBytes: 1 << 20,
  updatesBytes: 2 << 20,
  shardBytes: 16 << 20,
  shardJSONBytes: 32 << 20,
  manifestBytes: 8 << 20,
  chapterBytes: 16 << 20,
  imageBytes: 32 << 20,
  wikiBytes: 1 << 20,
  wikiEntries: 5_000,
  shards: 1_000,
  catalogShardBytes: 64 << 20,
  catalogEntries: 200_000,
  chapterNumber: 1_000_000,
  languageBytes: 35,
  tagBytes: 64,
  entriesPerShard: 5_000,
  chaptersPerNovel: 20_000,
  imagesPerNovel: 5_000,
  publishedUpdates: 500,
  readableUpdates: 2_000,
  manifestFileBytes: 4 << 20,
  pathBytes: 512,
  textBytes: 1_024,
  descriptionBytes: 20_000,
  tags: 64,
  genres: 16,
  revisionBytes: 128,
  identifierBytes: 256,
  publishedIdBytes: 128,
  vocabularyBytes: 64,
  wordsMaximum: 2_147_483_647,
} as const;

export const CATALOG_FORMAT = 'com.shadow.apps.reader.catalog';
export const CATALOG_VERSION = 1;
export const CLOCK_SLACK_MILLIS = 24 * 60 * 60 * 1_000;
export const STATUSES = ['ongoing', 'completed', 'hiatus'] as const;
export const KINDS = ['text', 'comic'] as const;
export const IMAGE_ROLES = ['cover', 'character', 'scene', 'reference'] as const;
export const GALLERY_KINDS = ['character', 'location', 'item', 'faction', 'creature', 'power', 'concept'] as const;
export const CHARACTER_ROLES = ['male lead', 'female lead', 'side'] as const;
