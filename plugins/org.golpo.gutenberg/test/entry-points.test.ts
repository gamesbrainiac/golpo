// The entry points of the Project Gutenberg plugin before the frozen catalogue exists (task 4.5): both reject
// with `not-entitled` reason `not-found`, and the plugin sends no request. Run in the SDK's MockHost, no network.
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { bundlePlugin, type HarnessEngine, MockHost, PluginFault } from '@golpo/plugin-sdk';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8'));

let bundle: string;
beforeAll(async () => {
  const built = await bundlePlugin({ projectDir: DIR, entry: join(DIR, 'src/index.ts') });
  expect(built.problems).toEqual([]);
  bundle = built.code ?? '';
});

const open: HarnessEngine[] = [];
afterEach(async () => {
  for (const engine of open.splice(0)) await engine.dispose();
});

async function rejectionOf(entry: 'searchTexts' | 'getTextDownload', args: unknown[]) {
  const host = new MockHost({ manifest: MANIFEST });
  const engine = await host.load(bundle, { entryPoints: ['searchTexts', 'getTextDownload'] });
  open.push(engine);
  let caught: unknown;
  try {
    await engine.call(entry, args);
  } catch (error) {
    caught = error;
  }
  const urls = host.calls.filter((c) => c.member === 'fetch');
  return { caught, urls };
}

describe('Project Gutenberg entry points before the catalogue (task 4.5)', () => {
  it.each([
    ['searchTexts', [{ text: 'dracula' }, null]],
    ['getTextDownload', ['345', 'epub']],
  ] as const)('%s rejects with not-entitled reason not-found and sends no request', async (entry, args) => {
    const { caught, urls } = await rejectionOf(entry, [...args]);
    expect(caught).toBeInstanceOf(PluginFault);
    const fault = caught as PluginFault & { thrown?: { code?: string; reason?: string } };
    expect(fault.thrown?.code ?? fault.code).toBe('not-entitled');
    expect(fault.thrown?.reason ?? fault.reason).toBe('not-found');
    expect(urls).toEqual([]);
  });
});
