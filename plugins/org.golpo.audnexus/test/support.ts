// The plugin in the SDK's MockHost, with its controllable clock and the fixtures: no network.
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { bundlePlugin, type Fixture, type HarnessEngine, MockClock, MockHost, parseFixtureFile, PluginFault } from '@golpoaudio/plugin-sdk';
import { afterEach, expect } from 'vitest';

export const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
export const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8'));

let bundle: Promise<string> | undefined;
const load = () =>
  (bundle ??= bundlePlugin({ projectDir: DIR, entry: join(DIR, 'src/index.ts') }).then((built) => {
    expect(built.problems).toEqual([]);
    return built.code ?? '';
  }));

const open: HarnessEngine[] = [];
afterEach(async () => {
  for (const engine of open.splice(0)) await engine.dispose();
});

export const url = (q: string, region = 'us') =>
  `https://api.audnex.us/books/search?q=${encodeURIComponent(q).replace(/[!'()*]/g, (c) => `%${c.charCodeAt(0).toString(16).toUpperCase()}`)}&region=${region}`;

export function answer(address: string, status: number, body: unknown, headers: Record<string, string> = {}): Fixture[] {
  return parseFixtureFile(
    JSON.stringify({ format: 1, fixtures: [{ request: { method: 'GET', url: address }, response: { status, headers: { 'content-type': 'application/json', ...headers }, body } }] }),
    'inline',
  );
}

/** A book of the service with every field; `n` makes the id. */
export const book = (n: number, more: object = {}) => ({
  asin: `B${String(n).padStart(9, '0')}`,
  title: 'Same',
  authors: [{ name: 'Test Author' }],
  narrators: [{ name: 'Test Reader' }],
  runtimeLengthMin: 100,
  formatType: 'unabridged',
  ...more,
});

export async function session(inline?: Fixture[], region?: string) {
  const clock = new MockClock();
  const host = new MockHost({ manifest: MANIFEST, clock, ...(inline === undefined ? { fixturesDir: join(DIR, 'fixtures') } : { fixtures: inline }) });
  if (region !== undefined) host.settings.setValue('region', region);
  const engine = await host.load(await load(), { entryPoints: ['lookupMetadata'] });
  open.push(engine);
  const lookup = async (query: object) => (await engine.call('lookupMetadata', [query])) as any[];
  return {
    host,
    clock,
    lookup,
    urls: () => host.calls.filter((c) => c.member === 'fetch').map((c) => String(c.args[0])),
    byTitle: (title: string) => lookup({ title, authors: ['Test Author'] }),
  };
}

export async function thrown(promise: Promise<unknown>): Promise<{ code?: string; reason?: string; retryAfterSeconds?: number; message?: string }> {
  const error = await promise.then(
    () => undefined,
    (e: unknown) => e,
  );
  expect(error).toBeInstanceOf(PluginFault);
  return (error as PluginFault).thrown ?? { code: (error as PluginFault).code };
}
