// Shared by repo-settings.test.mjs and the "Squash merge only" step (task FND-708): a temporary folder with the
// fake gh (fake-gh.sh) first on PATH. Nothing here reaches GitHub.
import { spawnSync } from 'node:child_process';
import { chmodSync, copyFileSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const script = join(here, '..', 'repo-settings.sh');

/** A temporary folder with the fake gh on PATH; `run` returns the result and the logged calls. */
export function fixture(initial = 'true true true false', policy = 'first_time_contributors_new_to_github') {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-repo-settings-'));
  const bin = join(dir, 'bin');
  mkdirSync(bin);
  copyFileSync(join(here, 'fake-gh.sh'), join(bin, 'gh'));
  chmodSync(join(bin, 'gh'), 0o755);
  const log = join(dir, 'calls.log');
  const state = join(dir, 'state');
  writeFileSync(log, '');
  writeFileSync(state, initial + '\n');
  writeFileSync(state + '.policy', policy + '\n');
  return {
    dir,
    state: () => readFileSync(state, 'utf8').trim(),
    policy: () => readFileSync(state + '.policy', 'utf8').trim(),
    calls: () => readFileSync(log, 'utf8').split('\n').filter(Boolean),
    run(args, { input = '', env = {} } = {}) {
      const r = spawnSync('bash', [script, ...args], {
        encoding: 'utf8',
        input,
        env: { ...process.env, ...env, PATH: `${bin}:${process.env.PATH}`, FAKE_GH_LOG: log, FAKE_GH_STATE: state },
      });
      return { code: r.status, out: r.stdout, err: r.stderr };
    },
    cleanup: () => rmSync(dir, { recursive: true, force: true }),
  };
}
