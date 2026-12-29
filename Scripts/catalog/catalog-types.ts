export interface ShardRef {
  path: string;
  count: number;
  bytes: number;
  sha256: string;
}

export interface IndexFile {
  format: string;
  version: number;
  name: string;
  contact: string;
  updatedAt: string;
  count: number;
  shards: ShardRef[];
  updates?: string;
  capabilities?: { search?: string | null };
}

export interface EntryFile {
  id: string;
  revision: string;
  status?: string;
  title: string;
  author?: string;
  language?: string;
  kind?: string;
  genres?: string[];
  tags?: string[];
  description?: string;
  chapters: number;
  plannedChapters?: number;
  words?: number;
  updatedAt?: string;
  cover?: string;
  novel: string;
}

export interface ChangeFile {
  id: string;
  revision: string;
  chapters: number;
  at: string;
}

export interface ChapterFile {
  id: string;
  number: number;
  title: string;
  words: number;
  sha256: string;
  bytes: number;
  path: string;
}

export interface ImageFile {
  id: string;
  role: string;
  chapter?: string;
  sha256: string;
  bytes?: number;
  path: string;
  file?: string;
  caption?: string;
}

export interface GalleryFile {
  kind: string;
  role?: string;
  name: string;
  description?: string;
  firstChapter?: string;
  images: string[];
}

export interface ManifestFile {
  id: string;
  revision: string;
  status?: string;
  bundle?: { path: string; bytes: number; sha256: string };
  chapters: ChapterFile[];
  images: ImageFile[];
  gallery?: GalleryFile[];
  wiki?: { path: string; bytes: number; sha256: string };
}

export interface CatalogTree {
  index: IndexFile;
  entries: EntryFile[];
  feed: ChangeFile[];
}
