export const buildUsage = (): string =>
  [
    'Usage:',
    '  bun Scripts/catalog/publish-catalog.ts publish --source <dir> --out <dir> [--now <instant>] [--prune] [--shard-size <n>] [--zip-threshold <bytes>]',
    '  bun Scripts/catalog/publish-catalog.ts check <catalog dir> [--previous <earlier catalog dir>] [--strict]',
    '',
    'Exit codes: 0 done, 1 the source or the tree breaks the contract, 2 wrong usage.',
  ].join('\n');
