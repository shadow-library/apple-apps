import { parseArgs } from 'node:util';

import { buildUsage } from './usage';
import { publishCatalog } from './build-catalog';
import { checkCatalog, directorySource } from './check-catalog';
import { CatalogToolError } from './catalog-error';
import { parseInstant } from './catalog-text';

const OPTIONS = {
  source: { type: 'string' },
  out: { type: 'string' },
  now: { type: 'string' },
  previous: { type: 'string' },
  'shard-size': { type: 'string' },
  'zip-threshold': { type: 'string' },
  prune: { type: 'boolean' },
  strict: { type: 'boolean' },
  help: { type: 'boolean', short: 'h' },
} as const;

function integer(value: string | undefined, name: string): number | undefined {
  if (value === undefined) return undefined;
  if (!/^\d+$/.test(value)) throw new CatalogToolError('usage', `--${name} must be a whole number`);
  return Number(value);
}

export async function run(argv: string[], log: (line: string) => void = console.log, warn: (line: string) => void = console.error): Promise<number> {
  try {
    const { values, positionals } = parseArgs({ args: argv, options: OPTIONS, allowPositionals: true });
    const [command, directory] = positionals;
    if (values.help || command === undefined) {
      log(buildUsage());
      return values.help ? 0 : 2;
    }
    const given = Object.keys(values).filter((name) => name !== 'help');
    const accepted = command === 'publish' ? ['source', 'out', 'now', 'shard-size', 'zip-threshold', 'prune'] : ['previous', 'strict'];
    const ignored = given.filter((name) => !accepted.includes(name));
    if ((command === 'publish' || command === 'check') && ignored.length > 0) {
      throw new CatalogToolError('usage', `${command} does not take ${ignored.map((name) => `--${name}`).join(', ')}`);
    }
    if (command === 'publish') {
      if (values.source === undefined || values.out === undefined || positionals.length > 1) throw new CatalogToolError('usage', 'publish needs --source and --out');
      const now = values.now === undefined ? Date.now() : parseInstant(values.now);
      if (now === undefined) throw new CatalogToolError('usage', '--now must be an instant such as 2026-12-06T08:00:00Z');
      const result = await publishCatalog({
        source: values.source,
        out: values.out,
        now,
        prune: values.prune,
        shardSize: integer(values['shard-size'], 'shard-size'),
        zipThreshold: integer(values['zip-threshold'], 'zip-threshold'),
      });
      for (const message of result.warnings) warn(`warning: ${message}`);
      for (const path of result.removed) log(`removed ${path}`);
      for (const change of result.changes) log(`changed ${change.id} ${change.revision} (${change.chapters} chapters)`);
      log(`published to ${values.out}: ${result.written.length} written, ${result.unchanged} unchanged, ${result.removed.length} removed`);
      return 0;
    }
    if (command === 'check') {
      if (directory === undefined || positionals.length > 2) throw new CatalogToolError('usage', 'check needs the directory of a catalog');
      const result = await checkCatalog(directorySource(directory), {
        strict: values.strict,
        previous: values.previous === undefined ? undefined : directorySource(values.previous),
      });
      for (const violation of result.violations) warn(`${violation.path}: [${violation.rule}] ${violation.message}`);
      if (result.violations.length > 0) {
        warn(`${result.violations.length} violation${result.violations.length === 1 ? '' : 's'}`);
        return 1;
      }
      log(`${directory} satisfies catalog contract v1: ${result.tree?.entries.length ?? 0} novels, ${result.files} files`);
      return 0;
    }
    throw new CatalogToolError('usage', `unknown command ${command}`);
  } catch (error) {
    if (error instanceof CatalogToolError) {
      warn(`${error.code}: ${error.message}`);
      return error.code === 'usage' ? 2 : 1;
    }
    if (error instanceof TypeError && 'code' in error && String(error.code).startsWith('ERR_PARSE_ARGS')) {
      warn(`usage: ${error.message}`);
      return 2;
    }
    warn(`publish.io: ${error instanceof Error ? error.message : String(error)}`);
    return 1;
  }
}

if (import.meta.main) process.exit(await run(process.argv.slice(2)));
