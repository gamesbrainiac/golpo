// Test-removal and skip-marker detector (bootstrap-foundation task 5.8, quality-gates scenario "Skipped or
// deleted tests"): a change that deletes a test file, removes a test case without a replacement or adds a
// skip marker fails, and every affected test is listed. There is no acknowledgement for this check (the
// `guardrail-ack` label belongs to the guardrail-file check, task 7.7): the spec says the pipeline fails.
//
// usage: node tools/guardrails/test-removal.mjs [--base REF] [--head REF] [--root DIR]
//   --base  default `main`; the diff is taken from the merge base of BASE and HEAD to HEAD
//   --head  default `HEAD`
//   --root  the repository to read (default: the current directory)
// output: one line per finding, `<file>:<line>: <kind>: <test name>`, then a count line.
// exit 0: clean; 1: findings; 2: usage error or a git failure.
//
// Detected (each case found with a small masking scanner, so a marker or a test call inside a string or a
// comment never counts):
//   deleted test file   a test file removed (a rename, or tests that all reappear elsewhere, is not a removal)
//   removed test        a test case that exists in the old side and has no replacement: not the same name
//                       anywhere in the changed files, not a reworded case in the same file (same body or a
//                       similar name)
//   added skip marker   Dart `skip:` (not false/null), `@Skip`, `markTestSkipped`; vitest and node:test
//                       `.skip` `.todo` `.only`, `xit` `xtest` `xdescribe`, `t.skip` `t.todo`, `{ skip: ... }`;
//                       Gherkin `@wip` or `@owner-run` added to a scenario that existed without it (a NEW
//                       scenario may carry `@wip @TASK`: that is the convention); Kotlin `@Ignore`,
//                       `@Disabled`; Swift `XCTSkip`, `XCTSkipIf`, `XCTSkipUnless`.
// Markers are compared by (kind, test name) with the old side, after following renamed tests, so a moved or
// renamed test that already carried a marker is not reported.
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

// ---------------------------------------------------------------- which files are tests

const GENERATED = /(^|\/)(node_modules|build|\.dart_tool)\//;
// app/test/bdd is a generated copy of features/ (tools/bdd/sync-features.sh): the source is reported.
const GENERATED_COPY = /^app\/test\/bdd\//;

/** `{lang, strict}` for a test file path, or null. `strict`: the file name alone proves it is a test file. */
export function classify(path) {
  if (GENERATED.test(path) || GENERATED_COPY.test(path)) return null;
  const name = path.slice(path.lastIndexOf('/') + 1);
  const inTestDir = /(^|\/)(test|tests|integration_test|__tests__|androidTest|Tests)\//.test(path);
  if (path.endsWith('.feature')) return { lang: 'gherkin', strict: true };
  if (path.endsWith('.dart')) {
    if (name.endsWith('_test.dart')) return { lang: 'dart', strict: true };
    return inTestDir ? { lang: 'dart', strict: false } : null;
  }
  if (/\.(m|c)?(j|t)sx?$/.test(path)) {
    if (/\.(test|spec)\.[^.]+$/.test(name)) return { lang: 'js', strict: true };
    return inTestDir ? { lang: 'js', strict: false } : null;
  }
  if (path.endsWith('.kt')) {
    if (/Tests?\.kt$/.test(name)) return { lang: 'kotlin', strict: true };
    return inTestDir ? { lang: 'kotlin', strict: false } : null;
  }
  if (path.endsWith('.swift')) {
    if (/Tests?\.swift$/.test(name)) return { lang: 'swift', strict: true };
    return inTestDir ? { lang: 'swift', strict: false } : null;
  }
  if (/(_test|\.test)\.sh$/.test(name) || /^test[_-].*\.sh$/.test(name)) return { lang: 'shell', strict: true };
  return null;
}

// ---------------------------------------------------------------- masking scanner

/** The text with the inside of comments and string literals blanked (newlines and offsets kept). */
export function mask(text, lang) {
  const out = text.split('');
  const n = text.length;
  const blank = (a, b) => {
    for (let k = a; k < b; k++) if (out[k] !== '\n') out[k] = ' ';
  };
  const triple = lang === 'dart' || lang === 'kotlin' || lang === 'swift';
  const backtick = lang === 'js' || lang === 'kotlin';
  let i = 0;
  while (i < n) {
    const c = text[i];
    const d = text[i + 1];
    if (c === '/' && d === '/') {
      let j = text.indexOf('\n', i);
      if (j < 0) j = n;
      blank(i, j);
      i = j;
      continue;
    }
    if (c === '/' && d === '*') {
      let j = text.indexOf('*/', i + 2);
      j = j < 0 ? n : j + 2;
      blank(i, j);
      i = j;
      continue;
    }
    const quote = c === '"' || (c === "'" && lang !== 'swift') || (backtick && c === '`');
    if (!quote) {
      i++;
      continue;
    }
    if (triple && c !== '`' && text.startsWith(c.repeat(3), i)) {
      const j = text.indexOf(c.repeat(3), i + 3);
      const end = j < 0 ? n : j + 3;
      blank(i + 3, Math.max(i + 3, end - 3));
      i = end;
      continue;
    }
    const raw = lang === 'dart' && text[i - 1] === 'r';
    let j = i + 1;
    while (j < n && text[j] !== c) {
      if (text[j] === '\\' && !raw) j++;
      else if (text[j] === '\n' && c !== '`') break;
      j++;
    }
    blank(i + 1, Math.min(j, n));
    i = j + 1;
  }
  return out.join('');
}

const lineOf = (text, offset) => {
  let line = 1;
  for (let k = 0; k < offset; k++) if (text.charCodeAt(k) === 10) line++;
  return line;
};
const squash = (s) => s.replace(/\s+/g, ' ').trim();

/** The string literal that starts at the quote `at` in the masked text, read from the original. */
function literalAt(original, masked, at) {
  const quote = masked[at];
  const close = masked.indexOf(quote, at + 1);
  return close < 0 ? '' : squash(original.slice(at + 1, close));
}

// ---------------------------------------------------------------- parsing one file

const CASE_RE = {
  dart: /(?<![\w$.])(?:testWidgets|test|testGoldens|testWithoutContext)\s*\(\s*(?=['"])/g,
  js: /(?<![\w$.])(?:(?:it|test|xit|xtest)(?:\.(?:skip|todo|only))?|(?:t|ctx|context)\.test(?:\.(?:skip|todo|only))?)\s*\(\s*(?=['"`])/g,
  swift: /\bfunc\s+(?=test\w*\s*\()/g,
  kotlin:
    /@(?:Test|ParameterizedTest|RepeatedTest)\b(?:\s*\([^)]*\))?(?:\s*@\w+(?:\([^)]*\))?)*\s*(?:(?:public|private|internal|suspend|override)\s+)*fun\s+(?=`|\w)/g,
};

// `own`: the marker is followed by a string literal that names the test or group it marks.
// `before`: an annotation: it marks the next test case.
const MARKERS = {
  dart: [
    { re: /(?<![\w$])skip\s*:(?!\s*(?:false|null)\b)/g, kind: 'skip:' },
    { re: /@Skip\b/g, kind: '@Skip', before: true },
    { re: /\bmarkTestSkipped\s*\(/g, kind: 'markTestSkipped' },
  ],
  js: [
    { re: /(?<![\w$.])(?:describe|suite|it|test)\.(skip|todo|only)\b/g, kind: (m) => `.${m[1]}`, own: true },
    { re: /(?<![\w$.])x(?:it|test|describe)\s*\(/g, kind: 'x-prefixed test', own: true },
    { re: /(?<![\w$])(?:t|ctx|context)\.(skip|todo)\s*\(/g, kind: (m) => `t.${m[1]}` },
    { re: /(?<![\w$])skip\s*:(?!\s*(?:false|null|undefined)\b)/g, kind: 'skip:' },
  ],
  kotlin: [
    { re: /@Ignore\b/g, kind: '@Ignore', before: true },
    { re: /@Disabled\w*/g, kind: '@Disabled', before: true },
  ],
  swift: [{ re: /\bXCTSkip(?:If|Unless)?\b/g, kind: 'XCTSkip' }],
};

/**
 * `{cases, markers}` of a source file. A case is `{name, line, offset, body}` (the body is the text up to
 * the next case, whitespace squashed); a marker is `{kind, line, owner}` (the test it marks).
 */
export function parseSource(text, lang) {
  if (lang === 'gherkin') return parseGherkin(text);
  if (lang === 'shell') return { cases: [], markers: [] };
  const masked = mask(text, lang);
  const cases = [];
  for (const m of masked.matchAll(CASE_RE[lang])) {
    const at = m.index + m[0].length;
    let name;
    if (lang === 'swift') name = /^\w+/.exec(text.slice(at))[0];
    else if (lang === 'kotlin') name = masked[at] === '`' ? literalAt(text, masked, at) : /^\w+/.exec(text.slice(at))[0];
    else name = literalAt(text, masked, at);
    const close = masked[at] === '`' || /['"]/.test(masked[at]) ? masked.indexOf(masked[at], at + 1) + 1 : at + name.length;
    cases.push({ name, line: lineOf(text, at), offset: at, bodyStart: close });
  }
  cases.forEach((c, k) => {
    const end = k + 1 < cases.length ? cases[k + 1].offset : text.length;
    c.body = squash(text.slice(c.bodyStart, end));
  });
  const markers = [];
  for (const spec of MARKERS[lang] ?? []) {
    for (const m of masked.matchAll(spec.re)) {
      const kind = typeof spec.kind === 'function' ? spec.kind(m) : spec.kind;
      let owner;
      if (spec.own) {
        const after = masked.slice(m.index + m[0].length).match(/^\s*\(?\s*(?=['"`])/);
        if (after) owner = literalAt(text, masked, m.index + m[0].length + after[0].length);
      }
      if (owner === undefined) {
        if (spec.before) owner = cases.find((c) => c.offset > m.index)?.name;
        else owner = [...cases].reverse().find((c) => c.offset <= m.index)?.name;
        owner ??= cases[0]?.name ?? '(file)';
      }
      markers.push({ kind, line: lineOf(text, m.index), owner });
    }
  }
  return { cases, markers };
}

/** Gherkin: scenarios with their effective tags (feature tags and own tags). */
function parseGherkin(text) {
  const lines = text.split('\n');
  const cases = [];
  let featureTags = [];
  let pending = [];
  let inFeature = false;
  let docstring = false;
  lines.forEach((raw, idx) => {
    const line = raw.trim();
    if (line.startsWith('"""') || line.startsWith('```')) {
      docstring = !docstring;
      return;
    }
    if (docstring || line === '' || line.startsWith('#')) return;
    if (line.startsWith('@')) {
      pending.push(...line.split('#')[0].trim().split(/\s+/).filter((t) => t.startsWith('@')));
      return;
    }
    if (/^Feature:/.test(line)) {
      featureTags = pending;
      pending = [];
      inFeature = true;
      return;
    }
    const sc = /^(?:Scenario Outline|Scenario Template|Scenario|Example):\s*(.*)$/.exec(line);
    if (sc && inFeature) {
      cases.push({ name: squash(sc[1]), line: idx + 1, tags: new Set([...featureTags, ...pending]), bodyLines: [] });
      pending = [];
      return;
    }
    if (/^(Rule|Background):/.test(line)) {
      pending = [];
      return;
    }
    cases.at(-1)?.bodyLines.push(line);
  });
  const markers = [];
  for (const c of cases) {
    c.body = squash(c.bodyLines.join(' '));
    for (const tag of ['@wip', '@owner-run']) if (c.tags.has(tag)) markers.push({ kind: tag, line: c.line, owner: c.name, gherkin: true });
  }
  return { cases, markers };
}

// ---------------------------------------------------------------- the comparison

const tokens = (name) => new Set(name.toLowerCase().split(/[^a-z0-9]+/).filter(Boolean));
function similarity(a, b) {
  const ta = tokens(a);
  const tb = tokens(b);
  if (ta.size === 0 || tb.size === 0) return 0;
  let both = 0;
  for (const t of ta) if (tb.has(t)) both++;
  return both / (ta.size + tb.size - both);
}
const SIMILAR = 0.5;

/**
 * Compares parsed old and new sides (arrays of `{path, lang, cases, markers, deleted}`; `old` and `neu`
 * hold each changed file once) and returns the findings.
 */
export function compare(oldFiles, newFiles) {
  const findings = [];
  const oldCases = oldFiles.flatMap((f) => f.cases.map((c) => ({ ...c, path: f.path, deleted: f.deleted, strict: f.strict })));
  const newCases = newFiles.flatMap((f) => f.cases.map((c) => ({ ...c, path: f.path })));

  // 1. the same name anywhere in the changed files (a move, a rename of the file, an untouched test)
  const freeNew = new Map();
  for (const c of newCases) freeNew.set(c.name, [...(freeNew.get(c.name) ?? []), c]);
  const unmatched = [];
  for (const o of oldCases) {
    const list = freeNew.get(o.name) ?? [];
    const k = Math.max(0, list.findIndex((c) => c.path === o.path));
    if (list.length > 0) list.splice(k, 1);
    else unmatched.push(o);
  }
  // 2. reworded: the same body, or a similar name in the same file
  const leftoverNew = [...freeNew.values()].flat();
  const renamed = new Map(); // old name -> new name
  const stillMissing = [];
  for (const o of unmatched) {
    let k = leftoverNew.findIndex((c) => c.body === o.body && o.body !== '');
    if (k < 0) {
      let best = SIMILAR;
      leftoverNew.forEach((c, idx) => {
        const s = c.path === o.path ? similarity(c.name, o.name) : 0;
        if (s >= best) {
          best = s;
          k = idx;
        }
      });
    }
    if (k >= 0) {
      renamed.set(o.name, leftoverNew[k].name);
      leftoverNew.splice(k, 1);
    } else stillMissing.push(o);
  }
  const wholeFile = new Set();
  for (const o of stillMissing) {
    findings.push({ path: o.path, line: o.line, kind: o.deleted ? 'deleted test file' : 'removed test', name: o.name });
    if (o.deleted) wholeFile.add(o.path);
  }
  // A deleted test file whose tests all reappeared (or that holds no test case at all) is reported as one line.
  for (const f of oldFiles) {
    if (f.deleted && !wholeFile.has(f.path) && f.cases.length === 0 && f.strict) {
      findings.push({ path: f.path, line: 1, kind: 'deleted test file', name: '(whole file)' });
    }
  }

  // 3. skip markers: new side against the old side's multiset, after following renames
  const oldNames = new Set(oldCases.map((c) => c.name));
  const budget = new Map();
  for (const f of oldFiles) {
    for (const m of f.markers) {
      const key = `${m.kind}|${renamed.get(m.owner) ?? m.owner}`;
      budget.set(key, (budget.get(key) ?? 0) + 1);
    }
  }
  for (const f of newFiles) {
    for (const m of f.markers) {
      // a scenario that is new may carry @wip or @owner-run: that is the convention
      if (m.gherkin && !oldNames.has(m.owner) && ![...renamed.values()].includes(m.owner)) continue;
      const key = `${m.kind}|${m.owner}`;
      const left = budget.get(key) ?? 0;
      if (left > 0) budget.set(key, left - 1);
      else findings.push({ path: f.path, line: m.line, kind: m.gherkin ? `added ${m.kind}` : `added skip marker ${m.kind}`, name: m.owner });
    }
  }
  return findings;
}

// ---------------------------------------------------------------- git

function git(root, args, { allowFail = false } = {}) {
  try {
    return execFileSync('git', args, { cwd: root, encoding: 'utf8', maxBuffer: 256 * 1024 * 1024, stdio: ['ignore', 'pipe', 'pipe'] });
  } catch (error) {
    if (allowFail) return null;
    throw new Error(`git ${args.join(' ')} failed: ${String(error.stderr ?? error.message).trim()}`);
  }
}

function changedFiles(root, from, head) {
  const tokensOut = git(root, ['diff', '--name-status', '-M', '-z', from, head]).split('\0');
  const files = [];
  for (let i = 0; i < tokensOut.length && tokensOut[i] !== ''; ) {
    const status = tokensOut[i][0];
    if (status === 'R' || status === 'C') {
      files.push({ status, oldPath: tokensOut[i + 1], path: tokensOut[i + 2] });
      i += 3;
    } else {
      files.push({ status, oldPath: tokensOut[i + 1], path: tokensOut[i + 1] });
      i += 2;
    }
  }
  return files;
}

/** The findings of the change from the merge base of `base` and `head` to `head`, in repository `root`. */
export function detect({ root = process.cwd(), base = 'main', head = 'HEAD' } = {}) {
  const from = git(root, ['merge-base', base, head]).trim();
  const oldFiles = [];
  const newFiles = [];
  for (const f of changedFiles(root, from, head)) {
    const kind = classify(f.path) ?? classify(f.oldPath);
    if (!kind) continue;
    if (f.status !== 'A' && f.status !== 'C') {
      const text = git(root, ['show', `${from}:${f.oldPath}`], { allowFail: true });
      if (text !== null) oldFiles.push({ path: f.oldPath, ...kind, ...parseSource(text, kind.lang), deleted: f.status === 'D' });
    }
    if (f.status !== 'D') {
      const text = git(root, ['show', `${head}:${f.path}`], { allowFail: true });
      if (text !== null) newFiles.push({ path: f.path, ...kind, ...parseSource(text, kind.lang) });
    }
  }
  return compare(oldFiles, newFiles);
}

export const formatFinding = (f) => `${f.path}:${f.line}: ${f.kind}: ${f.name}`;

export function main(argv, { out = (s) => process.stdout.write(s), err = (s) => process.stderr.write(s) } = {}) {
  const opts = { base: 'main', head: 'HEAD', root: process.cwd() };
  for (let i = 0; i < argv.length; i += 2) {
    const key = argv[i]?.replace(/^--/, '');
    if (!['base', 'head', 'root'].includes(key) || argv[i + 1] === undefined) {
      err('usage: node tools/guardrails/test-removal.mjs [--base REF] [--head REF] [--root DIR]\n');
      return 2;
    }
    opts[key] = argv[i + 1];
  }
  let findings;
  try {
    findings = detect(opts);
  } catch (error) {
    err(`test-removal: ${error.message}\n`);
    return 2;
  }
  for (const f of findings) out(`${formatFinding(f)}\n`);
  out(findings.length === 0 ? 'test-removal: no deleted tests and no added skip markers\n' : `test-removal: ${findings.length} finding(s)\n`);
  return findings.length === 0 ? 0 : 1;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) process.exitCode = main(process.argv.slice(2));
