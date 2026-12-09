// Single definition of the deferral tag rules (task 2.7). Used by tools/bdd/run.mjs,
// tools/bdd/tooling-skip.js and tools/trace. The Dart domain runner mirrors it in
// packages/golpo_core/test/bdd/runner.dart (`shouldSkip`); keep the two in step.
//
//   @wip <task-id>   not executed; listed as deferred with the task id.
//                    Written `@wip @FND-208` in feature files (plain Gherkin cannot
//                    carry a bare argument); `@wip FND-208` is read the same way by
//                    the trace parser. A @wip without a task id is an error.
//   @host            executed on the host; skipped when GOLPO_IN_CONTAINER=1.
//   @owner-run       never executed by agents or CI; listed as owner-run.

export const TASK_ID = /^[A-Za-z]+-\d+$/;

/**
 * Turns raw tag strings (['@wip', '@FND-208']) into [{name, value}]. When `@wip` is
 * present, the task id tag becomes its value wherever it sits in the list (the Dart
 * runner reports its tags sorted).
 */
export function fromStrings(strings) {
  const names = strings.map((s) => s.replace(/^@/, ''));
  const wip = names.includes('wip');
  const id = wip ? names.find((n) => TASK_ID.test(n)) ?? null : null;
  return names.filter((n) => n !== id).map((name) => ({ name, value: name === 'wip' ? id : null }));
}

/** True when the environment says tests run inside the container. */
export function inContainer(env = process.env) {
  return env.GOLPO_IN_CONTAINER === '1';
}

/**
 * Classifies a scenario's tags ([{name, value}]).
 * Returns {kind, taskId, error}: kind is 'run', 'deferred', 'owner-run' or 'host-only';
 * error is a message when a @wip tag carries no valid task id (kind is then 'deferred').
 */
export function classify(tags, { container = false } = {}) {
  const wip = tags.find((t) => t.name === 'wip');
  if (wip) {
    const ok = wip.value !== null && TASK_ID.test(wip.value);
    return { kind: 'deferred', taskId: ok ? wip.value : null, error: ok ? null : '@wip needs a task id, e.g. "@wip @FND-208"' };
  }
  if (tags.some((t) => t.name === 'owner-run')) return { kind: 'owner-run', taskId: null, error: null };
  if (container && tags.some((t) => t.name === 'host')) return { kind: 'host-only', taskId: null, error: null };
  return { kind: 'run', taskId: null, error: null };
}
