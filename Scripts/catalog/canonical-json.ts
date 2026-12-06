function sorted(value: unknown): unknown {
  if (Array.isArray(value)) return value.map(sorted);
  if (value === null || typeof value !== 'object') return value;
  const result: Record<string, unknown> = {};
  for (const key of Object.keys(value).sort()) {
    const member = (value as Record<string, unknown>)[key];
    if (member !== undefined) result[key] = sorted(member);
  }
  return result;
}

export const canonicalJSON = (value: unknown): string => JSON.stringify(sorted(value));

export const formatJSON = (value: unknown): Buffer => Buffer.from(JSON.stringify(sorted(value), null, 2) + '\n', 'utf8');
