// Comparison half of the flavour safety parity run (add-open-distribution task 1.9, OPN-109).
// Pure functions, no process spawning: parity.mjs runs the suites and feeds their JSON reporter output
// here; test/compare.test.mjs covers every rule below.
//
// A run is the list of tests one flavour executed. The two runs are at parity when
//   - each run executed at least one test in every part of the safety set,
//   - no test failed, errored or failed to load in either run,
//   - both runs contain exactly the same tests (file + full name, counted), and
//   - every test has the same result in both (passed or skipped),
// except the tests on the reviewed flavour-specific list (safety-set.mjs), each of which must show
// exactly the difference the list states: an entry whose difference has disappeared is stale and fails
// the run too, so the list cannot silently outgrow the code.

/**
 * Parses the output of `dart test -r json` / `flutter test -r json` (one JSON event per line; other lines
 * ignored) into the visible tests and the load failures.
 * @param {string} text reporter output
 * @param {(path: string) => string} relPath maps a suite path to the name used in keys
 * @returns {{tests: {file: string, name: string, status: 'passed'|'skipped'|'failed', error?: string}[], loadErrors: string[]}}
 */
export function parseReporter(text, relPath = (p) => p) {
  const suites = new Map();
  const started = new Map();
  const errors = new Map();
  const tests = [];
  const loadErrors = [];
  for (const line of text.split('\n')) {
    if (!line.startsWith('{')) continue;
    let e;
    try {
      e = JSON.parse(line);
    } catch {
      continue;
    }
    if (e.type === 'suite') suites.set(e.suite.id, e.suite.path ?? '');
    else if (e.type === 'testStart') started.set(e.test.id, e.test);
    else if (e.type === 'error' && !errors.has(e.testID)) errors.set(e.testID, String(e.error ?? '').split('\n')[0]);
    else if (e.type === 'testDone') {
      const t = started.get(e.testID);
      if (!t) continue;
      const file = relPath(suites.get(t.suiteID) ?? t.url ?? '');
      if (e.hidden) {
        // "loading <file>" and setUpAll/tearDownAll pseudo-tests: only their failure matters.
        if (e.result !== 'success') loadErrors.push(`${file} :: ${t.name}`);
        continue;
      }
      const status = e.skipped ? 'skipped' : e.result === 'success' ? 'passed' : 'failed';
      tests.push(status === 'failed' ? { file, name: t.name, status, error: errors.get(e.testID) ?? '' } : { file, name: t.name, status });
    }
  }
  return { tests, loadErrors };
}

/** The key of a test in both runs: `<part>:<file> :: <full test name>`. */
export const keyOf = (part, t) => `${part}:${t.file} :: ${t.name}`;

/** Multiset of key -> list of statuses (a file may declare two tests with the same name). */
function index(part, tests) {
  const m = new Map();
  for (const t of tests) {
    const k = keyOf(part, t);
    if (!m.has(k)) m.set(k, []);
    m.get(k).push(t.status);
  }
  for (const v of m.values()) v.sort();
  return m;
}

/**
 * Compares the two flavours' runs.
 * @param {{[part: string]: {store: ReturnType<typeof parseReporter> & {exit?: number}, open: ReturnType<typeof parseReporter> & {exit?: number}}}} runs
 * @param {{key: string, store: string, open: string, reason: string}[]} flavourSpecific reviewed list
 * @returns {{ok: boolean, problems: string[], counts: object, allowed: object[]}}
 */
export function compareRuns(runs, flavourSpecific) {
  const problems = [];
  const counts = {};
  const allowedSeen = new Set();
  const allowed = new Map(flavourSpecific.map((f) => [f.key, f]));
  for (const [part, { store, open }] of Object.entries(runs)) {
    counts[part] = {};
    for (const [flavour, run] of [['store', store], ['open', open]]) {
      const c = { total: run.tests.length, passed: 0, skipped: 0, failed: 0 };
      for (const t of run.tests) c[t.status]++;
      counts[part][flavour] = c;
      if (c.total === 0) problems.push(`${part} (${flavour}): no test ran`);
      else if (c.passed === 0) problems.push(`${part} (${flavour}): every test was skipped`);
      for (const t of run.tests) if (t.status === 'failed') problems.push(`${part} (${flavour}): failed: ${t.file} :: ${t.name}${t.error ? ` (${t.error.slice(0, 200)})` : ''}`);
      for (const l of run.loadErrors) problems.push(`${part} (${flavour}): did not load: ${l}`);
      if (run.exit !== undefined && run.exit !== 0 && c.failed === 0 && run.loadErrors.length === 0) {
        problems.push(`${part} (${flavour}): the test command exited ${run.exit} without a failing test`);
      }
    }
    const s = index(part, store.tests);
    const o = index(part, open.tests);
    for (const k of new Set([...s.keys(), ...o.keys()])) {
      const a = s.get(k) ?? [];
      const b = o.get(k) ?? [];
      const same = a.length === b.length && a.every((x, i) => x === b[i]);
      const entry = allowed.get(k);
      if (entry) {
        allowedSeen.add(k);
        const want = (flavour, got) => got.length === 1 && got[0] === entry[flavour];
        if (!want('store', a) || !want('open', b)) {
          problems.push(
            `flavour-specific entry no longer matches: ${k} (listed store=${entry.store} open=${entry.open}; ` +
              `got store=${a.join(',') || 'absent'} open=${b.join(',') || 'absent'})`,
          );
        }
        continue;
      }
      if (same) continue;
      if (a.length === 0) problems.push(`ran only in open: ${k}`);
      else if (b.length === 0) problems.push(`ran only in store: ${k}`);
      else problems.push(`different result: ${k} (store=${a.join(',')} open=${b.join(',')})`);
    }
  }
  for (const f of flavourSpecific) {
    if (!allowedSeen.has(f.key)) problems.push(`flavour-specific entry matches no test: ${f.key}`);
  }
  return { ok: problems.length === 0, problems, counts, allowed: flavourSpecific };
}
