// The texts conformance suite of the plugin SDK run on the plugin, offline (task 4.13): `golpo-plugin test
// --conformance` with every network route dead. The plugin has no fetch fixtures and sends no request.
import { spawnSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';

const DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const CLI = join(DIR, 'node_modules/.bin/golpo-plugin');
const DEAD = 'http://127.0.0.1:9';

describe('texts conformance suite, offline', () => {
  it('passes with no failure, no warning and no request', () => {
    const run = spawnSync(process.execPath, [CLI, 'test', '--conformance', DIR], {
      encoding: 'utf8',
      env: { ...process.env, HTTP_PROXY: DEAD, HTTPS_PROXY: DEAD, http_proxy: DEAD, https_proxy: DEAD, NO_PROXY: '', npm_config_offline: 'true' },
    });
    const out = `${run.stdout}${run.stderr}`;
    expect(run.status, out).toBe(0);
    expect(out).toMatch(/Conformant: \d+ passed, 0 failed, \d+ skipped, 0 warnings/);
    expect(out).toContain('0 request(s), all answered by fixtures');
    expect(out).not.toMatch(/unmatched|no fixture/i);
  });

  it('has no fetch fixtures and no test but the generator test names the catalogue download', () => {
    expect(existsSync(join(DIR, 'fixtures'))).toBe(false);
    for (const file of ['test/conformance.test.ts', 'test/download.test.ts', 'test/provenance.test.ts', 'test/search.test.ts']) {
      expect(readFileSync(join(DIR, file), 'utf8'), file).not.toContain(['--', 'download'].join(''));
    }
  });
});
