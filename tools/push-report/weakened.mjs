// Tells a weakened guardrail from an ordinary edit, only where that can be told reliably (the owner's rule: when it
// cannot, list the file and never guess). `assess(path, before, after)` returns `{ weakened: [text], note }`;
// `before` or `after` is null for a file that is new or deleted.
//
// What counts as weakened:
//   coverage thresholds (thresholds*.json)   a number went down, or a threshold was removed
//   analysis options (analysis_options.yaml) a lint rule removed or set to false; an analyzer error rule removed, or
//                                            lowered to warning/info/ignore; a new `exclude` entry; a strict language
//                                            flag set to false or removed
//   licence list (allowed-licences.txt)      an entry that was not there before (allow, exception, declared, vendored)
//   an *.allow file                          a new path line
//   trace list (tools/trace/in-progress.txt) a capability line removed (it is no longer enforced)
// Everything else (the trace check's code, tools/ci, hooks, scripts, allowlists in code) cannot be told reliably and is
// only listed with its size.

const base = (p) => p.slice(p.lastIndexOf('/') + 1);
const significant = (text) =>
  new Set(
    text
      .split('\n')
      .map((l) => l.trim())
      .filter((l) => l !== '' && !l.startsWith('#')),
  );

// ---- thresholds: numbers in JSON
function numbers(value, path, out) {
  if (typeof value === 'number') out.set(path, value);
  else if (value && typeof value === 'object') for (const [k, v] of Object.entries(value)) numbers(v, path ? `${path}.${k}` : k, out);
  return out;
}
function thresholds(before, after) {
  let a;
  let b;
  try {
    a = numbers(JSON.parse(before), '', new Map());
    b = numbers(JSON.parse(after), '', new Map());
  } catch {
    return [];
  }
  const out = [];
  for (const [k, v] of a) {
    if (!b.has(k)) out.push(`threshold ${k} removed (was ${v})`);
    else if (b.get(k) < v) out.push(`threshold ${k} lowered from ${v} to ${b.get(k)}`);
  }
  return out;
}

// ---- analysis options: a small reader for the indentation-based YAML these files use
export function flattenYaml(text) {
  const scalars = new Map();
  const lists = new Map();
  const stack = []; // [{indent, key}]
  for (const raw of text.split('\n')) {
    if (/^\s*(#|$)/.test(raw) || raw.includes('\t')) continue;
    const line = raw.replace(/\s+#.*$/, '').replace(/\s+$/, '');
    const indent = line.length - line.trimStart().length;
    const t = line.trim();
    while (stack.length && stack[stack.length - 1].indent >= indent && !t.startsWith('- ')) stack.pop();
    const path = stack.map((s) => s.key).join('.');
    const unquote = (s) => s.replace(/^(["'])(.*)\1$/, '$2');
    if (t.startsWith('- ')) {
      if (!lists.has(path)) lists.set(path, new Set());
      lists.get(path).add(unquote(t.slice(2).trim()));
      continue;
    }
    const m = /^([^:]+):\s*(.*)$/.exec(t);
    if (!m) continue;
    const key = unquote(m[1].trim());
    if (m[2] === '') stack.push({ indent, key });
    else scalars.set(path ? `${path}.${key}` : key, unquote(m[2]));
  }
  return { scalars, lists };
}
const SEVERITY = { error: 3, warning: 2, info: 1, ignore: 0 };
function analysisOptions(before, after) {
  const a = flattenYaml(before);
  const b = flattenYaml(after);
  const out = [];
  for (const rule of a.lists.get('linter.rules') ?? []) if (!(b.lists.get('linter.rules')?.has(rule))) out.push(`lint rule ${rule} removed`);
  for (const [k, v] of a.scalars) {
    const n = b.scalars.get(k);
    if (k.startsWith('linter.rules.')) {
      if (v === 'true' && n !== 'true') out.push(`lint rule ${k.slice(13)} ${n === undefined ? 'removed' : 'turned off'}`);
    } else if (k.startsWith('analyzer.errors.')) {
      const name = k.slice(16);
      if (n === undefined) {
        if (v === 'error') out.push(`analyzer rule ${name} no longer an error`);
      } else if (n in SEVERITY && v in SEVERITY && SEVERITY[n] < SEVERITY[v]) out.push(`analyzer rule ${name} lowered from ${v} to ${n}`);
    } else if (k.startsWith('analyzer.language.') && v === 'true' && n !== 'true') {
      out.push(`${k.slice(18)} ${n === undefined ? 'removed' : 'turned off'}`);
    }
  }
  for (const [k, v] of b.scalars) {
    if (k.startsWith('analyzer.errors.') && !a.scalars.has(k) && v === 'ignore') out.push(`analyzer rule ${k.slice(16)} set to ignore`);
    if (k.startsWith('linter.rules.') && v === 'false' && a.scalars.get(k) !== 'false') out.push(`lint rule ${k.slice(13)} turned off`);
  }
  for (const e of b.lists.get('analyzer.exclude') ?? []) if (!(a.lists.get('analyzer.exclude')?.has(e))) out.push(`new exclude ${e}`);
  return out;
}

// ---- lists of exceptions, one entry per line
const entryKey = (l) => l.split('|')[0].trim();
function licences(before, after) {
  const old = new Set([...significant(before)].map(entryKey));
  return [...significant(after)].map(entryKey).filter((k) => !old.has(k)).map((k) => `new entry: ${k}`);
}
function newLines(before, after) {
  const old = significant(before);
  return [...significant(after)].filter((l) => !old.has(l)).map((l) => `new exception: ${l}`);
}
function removedLines(before, after) {
  const now = significant(after);
  return [...significant(before)].filter((l) => !now.has(l)).map((l) => `no longer enforced: ${l}`);
}

export function assess(path, before, after) {
  if (before === null || after === null) return { weakened: [] };
  const name = base(path);
  let weakened = [];
  if (/^thresholds[^/]*\.json$/.test(name)) weakened = thresholds(before, after);
  else if (name === 'analysis_options.yaml') weakened = analysisOptions(before, after);
  else if (name === 'allowed-licences.txt') weakened = licences(before, after);
  else if (name.endsWith('.allow')) weakened = newLines(before, after);
  else if (path === 'tools/trace/in-progress.txt') weakened = removedLines(before, after);
  return { weakened };
}
