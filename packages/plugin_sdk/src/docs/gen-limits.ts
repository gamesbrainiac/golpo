import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { GenError } from './gen-core.js';
import type { Layout } from './paths.js';

/** Where the SDK's sources live, relative to the repository root. */
export const SDK_DIR = join('packages', 'plugin_sdk');

/** The limits of `policy/limits.json` by name. A name that two groups give different values is ambiguous. */
export interface Limits {
  readonly values: ReadonlyMap<string, number>;
  readonly ambiguous: ReadonlySet<string>;
}

export function loadLimits(layout: Layout): Limits {
  const file = join(layout.repoRoot, SDK_DIR, 'policy', 'limits.json');
  if (!existsSync(file)) throw new GenError(`${join(SDK_DIR, 'policy', 'limits.json')} not found`);
  const parsed = JSON.parse(readFileSync(file, 'utf8')) as { limits?: Record<string, Record<string, unknown>> };
  const values = new Map<string, number>();
  const ambiguous = new Set<string>();
  for (const group of Object.values(parsed.limits ?? {})) {
    for (const [name, value] of Object.entries(group)) {
      if (typeof value !== 'number') continue;
      if (values.has(name) && values.get(name) !== value) ambiguous.add(name);
      values.set(name, value);
    }
  }
  return { values, ambiguous };
}

/** Words that start the name of a limit. A backticked name in a doc comment that starts so must be a known limit. */
const LIMIT_NAME = /^(?:max|min|fetch|plugin|cookie|storage|secureStorage|log)[A-Z][A-Za-z0-9]*$/;

/**
 * The limits a doc comment names, in order of first mention: each backticked word that is a limit of the file.
 * A backticked word shaped like a limit name (`maxSomething`, `fetchSomething`) that the file lacks fails with
 * `context` in the message, so a renamed or misspelt limit cannot slip into a page.
 */
export function limitsNamedIn(text: string, limits: Limits, context: string): string[] {
  const found: string[] = [];
  for (const match of text.matchAll(/`([A-Za-z][A-Za-z0-9]*)`/g)) {
    const name = match[1] ?? '';
    if (limits.values.has(name)) {
      if (limits.ambiguous.has(name)) throw new GenError(`limit "${name}" named in ${context} has different values in limits.json`);
      if (!found.includes(name)) found.push(name);
    } else if (LIMIT_NAME.test(name)) {
      throw new GenError(`limit "${name}" named in ${context} is not in policy/limits.json`);
    }
  }
  return found;
}

const UNITS: readonly (readonly [RegExp, string])[] = [
  [/Bytes$/, 'bytes'],
  [/Chars$/, 'characters'],
  [/Ms$/, 'milliseconds'],
  [/Seconds$/, 'seconds'],
];

/** A limit as text, with the unit its name ends in: `1048576 bytes`. */
export function formatLimit(name: string, value: number): string {
  const unit = UNITS.find(([pattern]) => pattern.test(name))?.[1];
  return unit === undefined ? String(value) : `${value} ${unit}`;
}

/** How long a call to an entry point may run: `pluginCallDeadlineMs`, or the entry point's own `pluginCallDeadlinesMs` value. */
export interface CallDeadlines {
  readonly defaultMs: number;
  readonly byEntryPoint: ReadonlyMap<string, number>;
}

export function loadCallDeadlines(layout: Layout): CallDeadlines {
  const file = join(layout.repoRoot, SDK_DIR, 'policy', 'limits.json');
  if (!existsSync(file)) throw new GenError(`${join(SDK_DIR, 'policy', 'limits.json')} not found`);
  const parsed = JSON.parse(readFileSync(file, 'utf8')) as { limits?: { watchdog?: Record<string, unknown> } };
  const watchdog = parsed.limits?.watchdog ?? {};
  const defaultMs = watchdog['pluginCallDeadlineMs'];
  const own = watchdog['pluginCallDeadlinesMs'];
  if (typeof defaultMs !== 'number') throw new GenError('policy/limits.json has no watchdog.pluginCallDeadlineMs');
  const byEntryPoint = new Map<string, number>();
  if (typeof own === 'object' && own !== null) {
    for (const [name, value] of Object.entries(own)) if (typeof value === 'number') byEntryPoint.set(name, value);
  }
  return { defaultMs, byEntryPoint };
}
