// Size budget of the plugin (design D13, task 4.13): bundle at most 2,300,000 bytes and the whole package
// (manifest, bundle, icon, signature) at most 2.5 MiB uncompressed, half the host's 5 MiB package limit.
import { readFileSync, statSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { expect, it } from 'vitest';
import { bundlePlugin } from '@golpoaudio/plugin-sdk';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MAX_BUNDLE_BYTES = 2_300_000;
const MAX_PACKAGE_BYTES = 2.5 * 1024 * 1024;
const SIGNATURE_ALLOWANCE = 4096;

it('keeps the bundle and the package within budget', async () => {
  const built = await bundlePlugin({ projectDir: DIR, entry: join(DIR, 'src/index.ts') });
  expect(built.problems).toEqual([]);
  const bundleBytes = Buffer.byteLength(built.code ?? '');
  expect(bundleBytes).toBeLessThanOrEqual(MAX_BUNDLE_BYTES);
  const packageBytes = bundleBytes + statSync(join(DIR, 'manifest.json')).size + statSync(join(DIR, 'icon.svg')).size + SIGNATURE_ALLOWANCE;
  expect(packageBytes).toBeLessThanOrEqual(MAX_PACKAGE_BYTES);
  expect(JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8')).icon.file).toBe('icon.svg');
});
