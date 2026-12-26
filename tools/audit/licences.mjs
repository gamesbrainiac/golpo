// Licence audit of every shipped dependency (task FND-507, quality-gates "Dependency and licence audit").
// Offline and deterministic: it reads files only (pubspec.lock and the pub cache, package-lock.json and
// node_modules, the Gradle module cache, vendored LICENSE files) and compares each licence with the
// approved list in tools/audit/allowed-licences.txt. A licence that is unknown or cannot be read is a
// failure that names the package; "could not tell" is never "approved".
import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs';
import { homedir } from 'node:os';
import { join, relative, sep } from 'node:path';

export const UNKNOWN = 'UNKNOWN';
const SKIP_DIRS = new Set(['node_modules', '.git', '.dart_tool', 'build', '.claude', '.gradle', 'Pods']);

// ---------------------------------------------------------------- policy file

/**
 * Lines of `kind | field | field...`; `#` starts a comment.
 *   allow <SPDX id> | <reason>
 *   exception <ecosystem>:<name> | <SPDX expression the package is allowed to have> | <reason>
 *   declared <ecosystem>:<name> | <SPDX expression> | <evidence>   (only where the licence cannot be read)
 *   vendored <name> | <path of its licence file from the repo root> | <reason>
 * Every entry needs a reason; a malformed line throws, so a typo cannot silently approve anything.
 */
export function parsePolicy(text, source = 'policy') {
  const policy = { allow: new Map(), exception: new Map(), declared: new Map(), vendored: new Map() };
  text.split('\n').forEach((raw, i) => {
    const line = raw.replace(/\s+#.*$/, '').trim();
    if (!line || line.startsWith('#')) return;
    const where = `${source}:${i + 1}`;
    const space = line.search(/\s/);
    const kind = space < 0 ? line : line.slice(0, space);
    const fields = (space < 0 ? '' : line.slice(space)).split('|').map((f) => f.trim());
    const need = { allow: 2, exception: 3, declared: 3, vendored: 3 }[kind];
    if (!need) throw new Error(`${where}: unknown entry kind "${kind}"`);
    if (fields.length !== need || fields.some((f) => !f)) {
      throw new Error(`${where}: "${kind}" needs ${need} non-empty fields separated by "|" (the last is the reason)`);
    }
    const key = kind === 'allow' ? fields[0].toLowerCase() : fields[0];
    if (policy[kind].has(key)) throw new Error(`${where}: duplicate ${kind} entry "${fields[0]}"`);
    policy[kind].set(key, { id: fields[0], licence: fields[1], path: fields[1], reason: fields[need - 1], where });
  });
  return policy;
}

export function loadPolicy(file) {
  return parsePolicy(readFileSync(file, 'utf8'), file);
}

// ---------------------------------------------------------------- SPDX expressions

/** Tokens of an SPDX expression; null when it holds anything else. */
function tokenize(expr) {
  const tokens = expr.match(/\(|\)|[^\s()]+/g);
  return tokens && tokens.join(' ').length > 0 ? tokens : null;
}

/** Evaluates `expr` against `ok(id)`: OR needs one side, AND both; `X WITH Y` is one identifier. */
export function evaluateSpdx(expr, ok) {
  const tokens = tokenize(expr);
  if (!tokens) return false;
  let pos = 0;
  const peek = () => tokens[pos];
  const orExpr = () => {
    let value = andExpr();
    while (peek()?.toUpperCase() === 'OR') {
      pos++;
      const rhs = andExpr();
      value = value || rhs;
    }
    return value;
  };
  const andExpr = () => {
    let value = atom();
    while (peek()?.toUpperCase() === 'AND') {
      pos++;
      const rhs = atom();
      value = value && rhs;
    }
    return value;
  };
  const atom = () => {
    const t = tokens[pos++];
    if (t === undefined) throw new Error('truncated');
    if (t === '(') {
      const value = orExpr();
      if (tokens[pos++] !== ')') throw new Error('unbalanced');
      return value;
    }
    if (t === ')' || /^(and|or|with)$/i.test(t)) throw new Error('unexpected');
    let id = t;
    if (peek()?.toUpperCase() === 'WITH') {
      pos++;
      const exception = tokens[pos++];
      if (!exception) throw new Error('truncated');
      id = `${t} WITH ${exception}`;
    }
    return ok(id);
  };
  try {
    const value = orExpr();
    return pos === tokens.length ? value : false;
  } catch {
    return false;
  }
}

/** Normalises what a package declares into one SPDX-style string; null when it declares nothing. */
export function declaredLicence(value) {
  if (value == null) return null;
  if (typeof value === 'string') return value.trim() || null;
  if (Array.isArray(value)) {
    const parts = value.map(declaredLicence).filter(Boolean);
    return parts.length ? parts.join(' OR ') : null;
  }
  if (typeof value === 'object') return declaredLicence(value.type ?? value.name);
  return null;
}

// ---------------------------------------------------------------- licence text detection

const norm = (text) => text.toLowerCase().replace(/[\s*#>/-]+/g, ' ').replace(/[“”]/g, '"');

/** SPDX ids recognised in one licence text; [] when none is recognised. */
export function detectLicences(text) {
  const t = norm(text);
  const found = [];
  // The MPL text itself names the GPL family (its secondary licences), so it is checked first.
  if (t.includes('mozilla public license')) found.push(/version 2\.0|v\. ?2\.0/.test(t) ? 'MPL-2.0' : 'MPL');
  else if (t.includes('affero general public license')) found.push('AGPL-3.0');
  else if (t.includes('lesser general public license')) found.push('LGPL');
  else if (t.includes('general public license')) found.push('GPL');
  else if (t.includes('eclipse public license')) found.push('EPL');
  if (found.length) return found;
  if (t.includes('apache license') && /version 2\.0/.test(t)) found.push('Apache-2.0');
  if (t.includes('permission is hereby granted free of charge') || t.includes('permission is hereby granted, free of charge')) {
    found.push('MIT');
  }
  if (/permission to use, copy, modify,? and\/?o?r? ?distribute this software for any purpose with or without fee/.test(t)) {
    found.push(t.includes('0bsd') ? '0BSD' : 'ISC');
  }
  if (t.includes('redistribution and use in source and binary forms')) {
    const clauses = (t.match(/redistributions? (of source code|in binary form)/g) ?? []).length;
    const endorse = /neither the name|names? of its contributors|endorse or promote|may not be used to endorse/.test(t);
    if (endorse && clauses >= 2) found.push('BSD-3-Clause');
    else if (clauses >= 2) found.push('BSD-2-Clause');
  }
  if (t.includes('free and unencumbered software released into the public domain')) found.push('Unlicense');
  if (t.includes('creative commons') && t.includes('cc0')) found.push('CC0-1.0');
  if (t.includes('this software is provided \'as-is\'') && t.includes('altered source versions must be plainly marked')) {
    found.push('Zlib');
  }
  return found;
}

/** A licence expression for the text of one or more licence files; UNKNOWN when any file is unrecognised. */
export function licenceOfTexts(texts) {
  const ids = new Set();
  for (const text of texts) {
    const found = detectLicences(text);
    if (found.length === 0) return UNKNOWN;
    found.forEach((id) => ids.add(id));
  }
  return ids.size ? [...ids].join(' AND ') : UNKNOWN;
}

const LICENCE_FILE = /^(licen[cs]e|copying|unlicen[cs]e|notice)(\b|[-_.]|$)/i;

function licenceFiles(dir) {
  if (!existsSync(dir)) return null;
  return readdirSync(dir)
    .filter((n) => LICENCE_FILE.test(n) && !/^notice/i.test(n) && statSync(join(dir, n)).isFile())
    .sort();
}

// ---------------------------------------------------------------- collectors

/** Every file named `name` under `root` (skipping build output and other worktrees), repo-relative, sorted. */
function findFiles(root, name) {
  const out = [];
  const walk = (dir) => {
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      if (entry.isDirectory()) {
        if (!SKIP_DIRS.has(entry.name)) walk(join(dir, entry.name));
      } else if (entry.name === name) out.push(relative(root, join(dir, entry.name)).split(sep).join('/'));
    }
  };
  walk(root);
  return out.sort();
}

/** Dart and Flutter packages of pubspec.lock; licence from the files in the pub cache. */
function collectDart(root, opts) {
  const lock = join(root, 'pubspec.lock');
  if (!existsSync(lock)) return [];
  const cache = opts.pubCache ?? process.env.PUB_CACHE ?? join(homedir(), '.pub-cache');
  const out = [];
  const text = readFileSync(lock, 'utf8');
  const blocks = text.split(/\n(?=  [^\s#][^\n]*:\n)/).slice(1);
  for (const block of blocks) {
    const get = (key) => block.match(new RegExp(`^\\s+${key}: "?([^"\\n]*)"?$`, 'm'))?.[1];
    const name = block.match(/^ {2}([^\s:]+):/)?.[1];
    const source = get('source');
    const version = get('version') ?? '?';
    const dep = get('dependency') ?? '';
    const scope = dep === 'direct main' ? 'runtime' : dep === 'direct dev' ? 'development' : 'transitive';
    const entry = { ecosystem: 'dart', name, version, scope, licence: null, detail: '' };
    if (source === 'hosted') {
      const host = new URL(get('url') ?? 'https://pub.dev').host;
      const dir = join(cache, 'hosted', host, `${name}-${version}`);
      const files = licenceFiles(dir);
      if (files === null) entry.detail = `package not found in the pub cache (${dir}); run pub get`;
      else if (files.length === 0) entry.detail = 'no licence file in the package';
      else {
        entry.licence = licenceOfTexts(files.map((f) => readFileSync(join(dir, f), 'utf8')));
        entry.detail = `from ${files.join(', ')}`;
      }
    } else {
      entry.detail = `source ${source} (not a downloaded package)`;
    }
    out.push(entry);
  }
  return out;
}

/** npm packages of every package-lock.json; runtime or development by the lockfile's `dev` flag. */
function collectNpm(root) {
  const out = [];
  for (const lockPath of findFiles(root, 'package-lock.json')) {
    const dir = join(root, lockPath, '..');
    const lock = JSON.parse(readFileSync(join(root, lockPath), 'utf8'));
    const where = relative(root, dir).split(sep).join('/') || '.';
    for (const [key, p] of Object.entries(lock.packages ?? {})) {
      if (key === '' || p.link) continue;
      const name = p.name ?? key.slice(key.lastIndexOf('node_modules/') + 'node_modules/'.length);
      let licence = declaredLicence(p.license);
      let detail = 'from package-lock.json';
      if (!licence) {
        const pj = join(dir, key, 'package.json');
        if (existsSync(pj)) {
          const meta = JSON.parse(readFileSync(pj, 'utf8'));
          licence = declaredLicence(meta.license ?? meta.licenses);
          detail = 'from node_modules package.json';
        }
      }
      if (!licence) detail = 'no licence in package-lock.json and none in node_modules';
      const scope = p.dev || p.devOptional ? 'development' : 'runtime';
      out.push({ ecosystem: 'npm', name, version: p.version ?? '?', scope, licence, detail, project: where });
    }
  }
  return out;
}

const POM_LICENCE_NAMES = [
  [/apache.*(license|licence).*2\.0|apache-2\.0/i, 'Apache-2.0'],
  [/^(the )?mit( license)?$/i, 'MIT'],
  [/eclipse public license.*1\.0|^epl-?1\.0$/i, 'EPL-1.0'],
  [/eclipse public license.*2\.0|^epl-?2\.0$/i, 'EPL-2.0'],
  [/general public license.*2.*classpath/i, 'GPL-2.0 WITH Classpath-exception-2.0'],
  [/bsd.*3|3-clause bsd/i, 'BSD-3-Clause'],
  // Google's own terms are not an SPDX licence; a LicenseRef- identifier lets a policy entry name them
  // (the plain name has spaces, which an SPDX expression cannot hold). Never allowed generally.
  [/^android software development kit license$/i, 'LicenseRef-Android-SDK-Licence'],
];

function pomLicences(pom) {
  const block = pom.match(/<licenses>([\s\S]*?)<\/licenses>/)?.[1];
  if (!block) return null;
  const names = [...block.matchAll(/<name>([\s\S]*?)<\/name>/g)].map((m) => m[1].trim().replace(/\s+/g, ' '));
  if (names.length === 0) return null;
  // Several <license> elements in a POM are alternatives to choose from (Maven convention).
  return names.map((n) => POM_LICENCE_NAMES.find(([re]) => re.test(n))?.[1] ?? n).join(' OR ');
}

/**
 * Gradle dependencies written as `configuration("group:artifact:version")` in build.gradle(.kts) files.
 * Only these direct, declared ones can be read without a build; their transitive closure cannot.
 * The licence comes from the POM in the Gradle module cache; without it, a `declared` policy entry.
 */
function collectGradle(root, opts) {
  const cache = join(opts.gradleHome ?? process.env.GRADLE_USER_HOME ?? join(homedir(), '.gradle'), 'caches/modules-2/files-2.1');
  const out = [];
  for (const rel of [...findFiles(root, 'build.gradle.kts'), ...findFiles(root, 'build.gradle')]) {
    const text = readFileSync(join(root, rel), 'utf8').replace(/\/\/[^\n]*/g, '');
    const re = /\b(\w+)\s*\(?\s*["']([\w.-]+):([\w.-]+):([\w.+-]+)["']/g;
    for (const [, config, group, artifact, version] of text.matchAll(re)) {
      if (/^(classpath|id)$/.test(config)) continue;
      const scope = /test/i.test(config) ? 'development' : 'runtime';
      const entry = { ecosystem: 'gradle', name: `${group}:${artifact}`, version, scope, licence: null, detail: '', project: rel };
      const dir = join(cache, group, artifact, version);
      let pom = null;
      if (existsSync(dir)) {
        for (const hash of readdirSync(dir)) {
          const f = join(dir, hash, `${artifact}-${version}.pom`);
          if (existsSync(f)) pom = readFileSync(f, 'utf8');
        }
      }
      entry.licence = pom ? pomLicences(pom) : null;
      entry.detail = pom ? (entry.licence ? 'from the POM in the Gradle cache' : 'POM has no licence') : 'POM not in the Gradle cache (offline)';
      out.push(entry);
    }
  }
  return out;
}

/** Vendored native code named by `vendored` policy entries; licence from its licence file. */
function collectVendored(root, policy) {
  return [...policy.vendored.values()].map((v) => {
    const file = join(root, v.path);
    const entry = { ecosystem: 'vendored', name: v.id, version: '-', scope: 'runtime', licence: null, detail: '' };
    if (!existsSync(file)) entry.detail = `licence file ${v.path} not found`;
    else {
      entry.licence = licenceOfTexts([readFileSync(file, 'utf8')]);
      entry.detail = `from ${v.path}`;
    }
    return entry;
  });
}

// ---------------------------------------------------------------- judging

/** Adds `status` ('approved' | 'exception' | 'disallowed' | 'missing') and `licence` to one dependency. */
export function judge(dep, policy) {
  const key = `${dep.ecosystem}:${dep.name}`;
  const declared = policy.declared.get(key);
  let licence = dep.licence;
  let basis = dep.detail;
  if ((!licence || licence === UNKNOWN) && declared) {
    licence = declared.licence;
    basis = `declared in the policy: ${declared.reason}`;
  }
  const out = { ...dep, licence: licence ?? null, detail: basis };
  if (!licence) return { ...out, status: 'missing', message: `no licence found (${basis})` };
  if (licence === UNKNOWN) return { ...out, status: 'missing', message: `licence not recognised (${basis})` };
  if (evaluateSpdx(licence, (id) => policy.allow.has(id.toLowerCase()))) return { ...out, status: 'approved' };
  const exception = policy.exception.get(key);
  if (exception && evaluateSpdx(licence, (id) => evaluateSpdx(exception.licence, (e) => e.toLowerCase() === id.toLowerCase() || policy.allow.has(id.toLowerCase())))) {
    return { ...out, status: 'exception', exception: exception.reason };
  }
  const note = exception ? ` (the exception for ${key} covers ${exception.licence}, not this)` : '';
  return { ...out, status: 'disallowed', message: `licence ${licence} is not on the approved list${note}` };
}

/** Every shipped or development dependency of the tree at `root`, before any judgement. */
export function collectDependencies(root, policy, opts = {}) {
  return [...collectDart(root, opts), ...collectNpm(root), ...collectGradle(root, opts), ...collectVendored(root, policy)];
}

/** Audits the tree at `root`; returns every dependency judged, sorted. */
export function auditLicences(root, policy, opts = {}) {
  const deps = collectDependencies(root, policy, opts);
  return deps
    .map((d) => judge(d, policy))
    .sort((a, b) => `${a.ecosystem}:${a.name}:${a.version}`.localeCompare(`${b.ecosystem}:${b.name}:${b.version}`));
}

/** Text report: counts per licence, then every dependency that is not plainly approved, then the verdict. */
export function renderReport(results, { verbose = false } = {}) {
  const lines = [];
  const counts = new Map();
  for (const r of results) {
    const k = `${r.licence ?? '(none)'}`;
    counts.set(k, (counts.get(k) ?? 0) + 1);
  }
  lines.push(`licence audit: ${results.length} dependencies`);
  for (const [k, n] of [...counts].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))) lines.push(`  ${String(n).padStart(4)}  ${k}`);
  const bad = results.filter((r) => r.status === 'disallowed' || r.status === 'missing');
  const exc = results.filter((r) => r.status === 'exception');
  for (const r of exc) lines.push(`EXCEPTION ${r.ecosystem}:${r.name} ${r.version} (${r.scope}) ${r.licence}: ${r.exception}`);
  // One line per package and version, listing every project (lockfile or build file) that holds it.
  const grouped = new Map();
  for (const r of bad) {
    const key = `${r.ecosystem}:${r.name} ${r.version}|${r.message}`;
    const g = grouped.get(key) ?? { r, scopes: new Set(), projects: [] };
    g.scopes.add(r.scope);
    if (r.project) g.projects.push(r.project);
    grouped.set(key, g);
  }
  for (const { r, scopes, projects } of grouped.values()) {
    const where = [...scopes].join('/') + (projects.length ? `; in ${projects.join(', ')}` : '');
    lines.push(`FAIL ${r.ecosystem}:${r.name} ${r.version} (${where}): ${r.message}`);
  }
  if (verbose) for (const r of results) lines.push(`  ${r.status.padEnd(10)} ${r.ecosystem}:${r.name} ${r.version} ${r.scope} ${r.licence ?? '-'}`);
  lines.push(bad.length ? `FAIL licence audit: ${grouped.size} packages without an approved licence` : `PASS licence audit: ${results.length} dependencies, ${exc.length} by exception`);
  return lines.join('\n');
}
