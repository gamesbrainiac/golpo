#!/usr/bin/env node
// Refreshes tools/audit/notices/android-libraries.json: every library that ends up in the store and the open
// Android app, with its licence, copyright holder and NOTICE text, read from Gradle and the Gradle cache.
//
//   node tools/audit/android-libraries.mjs [--offline] [--gradle-home DIR] [--root DIR]   (make notices-refresh)
//
// This is the only step that runs Gradle (slow, needs a built checkout: `make build-android-store` once, which
// creates app/android/gradlew and resolves everything). notices.mjs and the tests only read the JSON it writes.
// The JSON holds the dependency inputs' hash: `make audit` fails when build.gradle(.kts) dependency lines or
// pubspec.lock changed since the last refresh (staleness below).
import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { existsSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { dirname, join, relative, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';
import { readZip, readZipBytes } from './zip.mjs';

const here = dirname(fileURLToPath(import.meta.url));
export const LIBRARIES_FILE = 'tools/audit/notices/android-libraries.json';
/** The Gradle configurations whose resolved libraries ship, per edition (Gradle flavour). */
export const CONFIGURATIONS = {
  store: ['storeReleaseRuntimeClasspath', 'coreLibraryDesugaring'],
  open: ['openReleaseRuntimeClasspath', 'coreLibraryDesugaring'],
};
const SKIP_DIRS = new Set(['node_modules', '.git', '.dart_tool', 'build', '.claude', '.gradle', 'Pods']);

// ---------------------------------------------------------------- inputs hash (staleness)

function findGradleFiles(root) {
  const out = [];
  const walk = (dir) => {
    for (const e of readdirSync(dir, { withFileTypes: true })) {
      if (e.isDirectory()) {
        if (!SKIP_DIRS.has(e.name)) walk(join(dir, e.name));
      } else if (e.name === 'build.gradle.kts' || e.name === 'build.gradle') {
        out.push(relative(root, join(dir, e.name)).split(sep).join('/'));
      }
    }
  };
  walk(root);
  return out.sort();
}

/**
 * What decides which Android libraries ship: the dependency lines of every build.gradle(.kts) (comments and
 * other settings do not count), plus pubspec.lock (the Flutter plugins bring their own Android libraries).
 */
export function inputsOf(root) {
  const files = {};
  for (const rel of findGradleFiles(root)) {
    const text = readFileSync(join(root, rel), 'utf8').replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/[^\n]*/g, '');
    const lines = text.split('\n').map((l) => l.trim()).filter((l) => /["'][\w.-]+:[\w.-]+(:[\w.+-]+)?["']/.test(l) || /^\s*(api|implementation|compileOnly|runtimeOnly|coreLibraryDesugaring)\b/.test(l));
    files[rel] = createHash('sha256').update(lines.join('\n')).digest('hex');
  }
  const lock = join(root, 'pubspec.lock');
  files['pubspec.lock'] = existsSync(lock) ? createHash('sha256').update(readFileSync(lock)).digest('hex') : null;
  return files;
}

/** [] when the committed list matches the tree's inputs; else one sentence per file that changed. */
export function staleness(root, list) {
  const now = inputsOf(root);
  const then = list.inputs ?? {};
  const names = [...new Set([...Object.keys(now), ...Object.keys(then)])].sort();
  return names
    .filter((n) => now[n] !== then[n])
    .map((n) => `${n} ${n in then ? (n in now ? 'changed' : 'was removed') : 'is new'} since the last refresh`);
}

// ---------------------------------------------------------------- Gradle output

/** Resolved coordinates ("group:artifact:version") of a `dependencies` tree; constraint lines are not libraries. */
export function parseDependencyTree(text) {
  const found = new Set();
  for (const line of text.split('\n')) {
    const m = line.match(/^[| +\\-]*([\w.-]+):([\w.-]+):([\w.+-]+)(?: -> ([\w.+-]+))?(.*)$/);
    if (!m || /\((c|n)\)/.test(m[5])) continue;
    found.add(`${m[1]}:${m[2]}:${m[4] ?? m[3]}`);
  }
  return [...found].sort();
}

// ---------------------------------------------------------------- the Gradle cache

const xmlText = (s) => s.replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, '$1').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&amp;/g, '&').replace(/\s+/g, ' ').trim();
const tag = (xml, name) => xml.match(new RegExp(`<${name}>([\\s\\S]*?)</${name}>`))?.[1];

/** Directory of one cached module version; null when it is not there. */
function moduleDir(cache, g, a, v) {
  const d = join(cache, g, a, v);
  return existsSync(d) ? d : null;
}

function fileOf(dir, name) {
  if (!dir) return null;
  for (const hash of readdirSync(dir)) {
    const f = join(dir, hash, name);
    if (existsSync(f)) return f;
  }
  return null;
}

/** The POM of g:a:v with its parents' licences and organisation filled in where it has none. */
function readPom(cache, g, a, v, depth = 0) {
  const file = fileOf(moduleDir(cache, g, a, v), `${a}-${v}.pom`);
  if (!file) return null;
  const xml = readFileSync(file, 'utf8').replace(/<!--[\s\S]*?-->/g, '');
  const licences = [...(tag(xml, 'licenses') ?? '').matchAll(/<license>([\s\S]*?)<\/license>/g)].map((m) => ({
    name: xmlText(tag(m[1], 'name') ?? ''),
    url: xmlText(tag(m[1], 'url') ?? ''),
  }));
  const withoutParent = xml.replace(/<parent>[\s\S]*?<\/parent>/, '');
  const org = tag(tag(withoutParent, 'organization') ?? '', 'name');
  const developers = [...(tag(withoutParent, 'developers') ?? '').matchAll(/<developer>([\s\S]*?)<\/developer>/g)]
    .map((m) => xmlText(tag(m[1], 'name') ?? tag(m[1], 'organization') ?? ''))
    .filter(Boolean);
  const pom = {
    name: xmlText(tag(withoutParent, 'name') ?? ''),
    url: xmlText(tag(withoutParent, 'url') ?? ''),
    licences,
    holder: org ? xmlText(org) : developers.length ? [...new Set(developers)].join(', ') : '',
    inception: xmlText(tag(withoutParent, 'inceptionYear') ?? ''),
  };
  const parent = xml.match(/<parent>([\s\S]*?)<\/parent>/)?.[1];
  if (parent && depth < 4 && (pom.licences.length === 0 || !pom.holder)) {
    const [pg, pa, pv] = ['groupId', 'artifactId', 'version'].map((t) => xmlText(tag(parent, t) ?? ''));
    const up = pg && pa && pv ? readPom(cache, pg, pa, pv, depth + 1) : null;
    if (up) {
      if (pom.licences.length === 0) pom.licences = up.licences;
      if (!pom.holder) pom.holder = up.holder;
      if (!pom.inception) pom.inception = up.inception;
    }
  }
  return pom;
}

const NOTICE_FILE = /(^|\/)(NOTICE|LICEN[CS]E|COPYING)([-_.][^/]*)?$/i;

/** LICENSE and NOTICE files inside a jar or aar (one level of nested jars, as an aar has classes.jar). */
function embeddedFiles(file) {
  const out = [];
  const scan = (zip, prefix) => {
    for (const [name, read] of zip) {
      if (name.endsWith('/')) continue;
      if (NOTICE_FILE.test(name) && !/\.(class|kotlin_module)$/.test(name)) out.push({ name: prefix + name, text: read().toString('utf8') });
    }
  };
  const zip = readZip(file);
  scan(zip, '');
  const inner = zip.get('classes.jar');
  if (inner) scan(readZipBytes(inner()), 'classes.jar!');
  return out;
}

const normText = (t) => t.replace(/\r\n?/g, '\n').replace(/[ \t]+$/gm, '').trim();
const sha = (t) => createHash('sha256').update(t).digest('hex').slice(0, 16);

/**
 * Facts about every coordinate; `overrides` supplies what a library's own POM does not say. Texts found inside the
 * artefacts (LICENSE and NOTICE files) are kept once, by hash, in `texts`; a library names the hashes it holds.
 */
export function describeLibraries(coordinates, cache, overrides = {}) {
  const libraries = {};
  const texts = {};
  const keep = (text) => {
    const t = normText(text);
    texts[sha(t)] = t;
    return sha(t);
  };
  for (const coordinate of coordinates) {
    const [g, a, v] = coordinate.split(':');
    const dir = moduleDir(cache, g, a, v);
    const pom = readPom(cache, g, a, v);
    const over = overrides[`${g}:${a}`] ?? overrides[g] ?? {};
    const binaries = dir
      ? readdirSync(dir).flatMap((h) => readdirSync(join(dir, h)).filter((f) => /\.(aar|jar)$/.test(f) && !/-sources\.jar$/.test(f)).map((f) => join(dir, h, f)))
      : [];
    const files = [];
    for (const b of binaries) {
      try {
        files.push(...embeddedFiles(b));
      } catch (e) {
        throw new Error(`cannot read ${coordinate}: ${e.message}`);
      }
    }
    const notices = [...new Map(files.filter((f) => /NOTICE/i.test(f.name)).map((f) => [keep(f.text), f.name.replace(/^classes\.jar!/, '')])).entries()].map(([text, file]) => ({ file, text }));
    const licenceTexts = [...new Set(files.filter((f) => /LICEN[CS]E|COPYING/i.test(f.name)).map((f) => keep(f.text)))].sort();
    libraries[coordinate] = {
      name: pom?.name || a,
      url: over.url ?? pom?.url ?? '',
      licences: over.licences ?? pom?.licences ?? [],
      holder: over.holder ?? pom?.holder ?? '',
      notices,
      licenceTexts,
    };
  }
  return { libraries, texts: Object.fromEntries(Object.entries(texts).sort()) };
}

// ---------------------------------------------------------------- CLI

function gradleDependencies(root, configuration, gradleHome, offline) {
  const dir = join(root, 'app/android');
  const gradlew = join(dir, 'gradlew');
  if (!existsSync(gradlew)) throw new Error(`${gradlew} is missing: run \`make build-android-store\` once so Flutter creates it`);
  const args = [...(offline ? ['--offline'] : []), '-q', ':app:dependencies', '--configuration', configuration];
  const env = { ...process.env, ...(gradleHome ? { GRADLE_USER_HOME: gradleHome } : {}) };
  return execFileSync(gradlew, args, { cwd: dir, env, encoding: 'utf8', maxBuffer: 64 << 20 });
}

export function refresh(root, { gradleHome, offline = false } = {}) {
  const cache = join(gradleHome ?? process.env.GRADLE_USER_HOME ?? join(homedir(), '.gradle'), 'caches/modules-2/files-2.1');
  const overridesFile = join(here, 'notices/android-overrides.json');
  const overrides = existsSync(overridesFile) ? JSON.parse(readFileSync(overridesFile, 'utf8')).libraries ?? {} : {};
  const byEdition = {};
  for (const [edition, configs] of Object.entries(CONFIGURATIONS)) {
    byEdition[edition] = [...new Set(configs.flatMap((c) => parseDependencyTree(gradleDependencies(root, c, gradleHome, offline))))].sort();
  }
  const all = [...new Set(Object.values(byEdition).flat())].sort();
  const { libraries, texts } = describeLibraries(all, cache, overrides);
  const editions = Object.fromEntries(Object.entries(byEdition));
  return {
    note: 'Written by `make notices-refresh` (tools/audit/android-libraries.mjs); do not edit by hand. Read by tools/audit/notices.mjs.',
    inputs: inputsOf(root),
    editions,
    libraries,
    texts,
  };
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const args = process.argv.slice(2);
  let root = resolve(here, '../..');
  let gradleHome;
  let offline = false;
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--root') root = resolve(args[++i]);
    else if (args[i] === '--gradle-home') gradleHome = resolve(args[++i]);
    else if (args[i] === '--offline') offline = true;
    else {
      console.error(`unknown argument ${args[i]}`);
      process.exit(2);
    }
  }
  try {
    const list = refresh(root, { gradleHome, offline });
    writeFileSync(join(root, LIBRARIES_FILE), `${JSON.stringify(list, null, 2)}\n`);
    const missing = Object.entries(list.libraries).filter(([, l]) => l.licences.length === 0).map(([c]) => c);
    console.log(`wrote ${LIBRARIES_FILE}: ${Object.keys(list.libraries).length} libraries (store ${list.editions.store.length}, open ${list.editions.open.length})`);
    if (missing.length) console.log(`no licence in the POM (add them to tools/audit/notices/android-overrides.json): ${missing.join(', ')}`);
    process.exit(missing.length ? 1 : 0);
  } catch (e) {
    console.error(`refresh failed: ${e.message}`);
    process.exit(2);
  }
}
