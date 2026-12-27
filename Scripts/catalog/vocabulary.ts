import tagList from './tags.json';

export const GENRES = [
  'Action',
  'Adventure',
  'Comedy',
  'Drama',
  'Eastern Fantasy',
  'Fantasy',
  'Historical',
  'Horror',
  'Mystery',
  'Psychological',
  'Romance',
  'Sci-fi',
  'Slice of Life',
  'Sports',
  'Supernatural',
  'Tragedy',
] as const;

const GENRE_ALIASES: Record<string, string[]> = {
  'Eastern Fantasy': ['Wuxia', 'Xianxia', 'Xuanhuan'],
  'Sci-fi': ['Science Fiction', 'SF'],
};

export const TAGS: Record<string, string[]> = tagList;

function index(names: Iterable<string>, aliases: Record<string, string[]>): Map<string, string> {
  const known = new Map<string, string>();
  for (const name of names) for (const spelling of [name, ...(aliases[name] ?? [])]) known.set(spelling.toLowerCase(), name);
  return known;
}

const genres = index(GENRES, GENRE_ALIASES);
const tags = index(Object.keys(TAGS), TAGS);

export const knownGenre = (name: string): string | undefined => genres.get(name.toLowerCase());
export const knownTag = (name: string): string | undefined => tags.get(name.toLowerCase());
export const isGenre = (value: unknown): boolean => (GENRES as readonly unknown[]).includes(value);
