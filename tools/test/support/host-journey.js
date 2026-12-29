import { spawnSync } from 'node:child_process';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';

// A device journey run on the host through its wrapper under app/test/e2e/, for the scenarios that read what it saw.
// The journey prints one line per step, "JOURNEY <step>: <what it saw>". It takes a minute or more, so it runs once
// per process, at the first question.
const repo = fileURLToPath(new URL('../../../', import.meta.url));

export const JOURNEY_TIMEOUT_MS = 8 * 60 * 1000;

/** The journey of `test`, relative to app/: { run(), saw(step) }. `defines`: NAME=value of the test build. */
export function hostJourney(test, defines = []) {
  let ran;

  /** Runs the journey once per process; answers { passed, output }. */
  function run() {
    ran ??= (() => {
      const r = spawnSync(
        'bash',
        ['-c', 'set -euo pipefail; source "$0/tools/lib/toolchain.sh"; cd "$0/app"; flutter_cmd test --reporter expanded "$@"', repo, ...defines.map((d) => `--dart-define=${d}`), test],
        { cwd: join(repo, 'app'), encoding: 'utf8', timeout: JOURNEY_TIMEOUT_MS - 10_000, maxBuffer: 64 * 1024 * 1024 },
      );
      const output = `${r.stdout ?? ''}${r.stderr ?? ''}${r.error ?? ''}`;
      return { passed: r.status === 0, output };
    })();
    return ran;
  }

  /** The one line the journey printed for [step]; fails with the journey's output when there is none. */
  function saw(step) {
    const { output } = run();
    const lines = output.split('\n').filter((l) => l.startsWith(`JOURNEY ${step}: `));
    assert.equal(lines.length, 1, `the journey printed one "${step}" line:\n${output.slice(-6000)}`);
    return lines[0].slice(`JOURNEY ${step}: `.length);
  }

  return { run, saw };
}
