import { spawnSync } from 'node:child_process';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';

// The companion text journey on the host (add-companion-texts 5.1, 5.2), shared by the scenarios of
// features/companion-texts/journey.feature and features/plugin-gutenberg/journey.feature. It takes about a minute, so
// one run serves both. The journey prints one line per step, "JOURNEY <step>: <what it saw>"; the steps read those.
const repo = fileURLToPath(new URL('../../../', import.meta.url));
const TEST = 'test/e2e/companion_text_journey_test.dart';

export const JOURNEY_TIMEOUT_MS = 8 * 60 * 1000;

let ran;

/** Runs the journey once per process; answers { passed, output, saw(step) }. */
export function companionJourney() {
  ran ??= (() => {
    const r = spawnSync(
      'bash',
      ['-c', 'set -euo pipefail; source "$0/tools/lib/toolchain.sh"; cd "$0/app"; flutter_cmd test --reporter expanded "$1"', repo, TEST],
      { cwd: join(repo, 'app'), encoding: 'utf8', timeout: JOURNEY_TIMEOUT_MS - 10_000, maxBuffer: 64 * 1024 * 1024 },
    );
    const output = `${r.stdout ?? ''}${r.stderr ?? ''}${r.error ?? ''}`;
    return { passed: r.status === 0, output };
  })();
  return ran;
}

/** The one line the journey printed for [step]; fails with the journey's output when there is none. */
export function saw(step) {
  const { output } = companionJourney();
  const lines = output.split('\n').filter((l) => l.startsWith(`JOURNEY ${step}: `));
  assert.equal(lines.length, 1, `the journey printed one "${step}" line:\n${output.slice(-6000)}`);
  return lines[0].slice(`JOURNEY ${step}: `.length);
}
