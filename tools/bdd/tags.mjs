// Single definition of the deferral tag rules (task 2.7). Used by tools/bdd/run.mjs,
// tools/bdd/tooling-skip.js and tools/trace. The Dart domain runner mirrors it in
// packages/golpo_bdd/lib/src/runner.dart (`shouldSkip`); keep the two in step.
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

// Layer tags: the suite that executes a scenario. A layer tag on the scenario or on its
// Feature line counts (both are in the tags a parser hands over). Every scenario needs one,
// @owner-run ones included. Two layer tags on one scenario are not an error (not checked).
export const LAYER_TAGS = ['domain', 'widget', 'tooling'];

/** The layer error for a scenario's tags ([{name, value}]), or null when one is present. */
export function layerError(tags) {
  if (tags.some((t) => LAYER_TAGS.includes(t.name))) return null;
  return `no layer tag: add @domain, @widget or @tooling to the scenario or its Feature`;
}

/**
 * Every tag error of a scenario's tags, as messages (empty when the tags are valid). The
 * feature-file tag rules live here and nowhere else: make trace and make bdd both call it.
 */
export function featureTagErrors(tags) {
  return [classify(tags).error, layerError(tags)].filter(Boolean);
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
