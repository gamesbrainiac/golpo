import { spawnSync } from 'node:child_process';
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, statSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { basename, dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import assert from 'node:assert/strict';
import { After } from '@cucumber/cucumber';
import { requireCli, sdkDir } from './sdk.js';

// Support for the @plugin-author-docs step definitions (task REF-701). The steps run the docs
// build and its checks for real, in scratch copies of the documentation, so the repository is
// never modified by a scenario (the one exception is the build output folder `docs-dist/`, which
// is a git-ignored build product). Until the documentation exists every step that needs it fails
// with "docs ... not found" or "npm script ... not found": the scenarios are deferred
// (@wip @REF-7xx) and REF-725 / REF-728 remove the tags as the docs tasks land.
//
// THE CONTRACT assumed of the documentation and its tooling (design D-docs of add-reference-plugins).
// Implementing tasks adjust it HERE, in this one file, when they make a scenario pass.
//
//   docs source          docs/plugins/ : README.md (index), STYLE.md, guides/*.md, reference/*.md (generated),
//                        examples/<capability>/ (complete plugins with manifest, src, tests, fixtures)
//   page front matter    `---` block with `targets: "1.0"` (the host API minor the page documents)
//   include directive    `<!-- include: <path relative to the page> -->` inside a fenced block's place; a path that
//                        does not exist fails the build, naming the page and the path
//   sample marks         the info string of every fenced block: `<lang> run | typecheck | illustrative`
//   tutorial             guides/getting-started.md: `sh run` blocks (commands) each followed by a ```text output```
//                        block holding the expected output
//   commands             npm scripts of packages/plugin_sdk (see SCRIPTS); every one accepts `--docs <docs/plugins dir>`
//                        (default: the repository's) and derives the repository root as `<docs>/../..`, so a scratch copy
//                        that mirrors docs/plugins, packages/plugin_sdk and plugins/ is a complete repository for it.
//                        `docs:build` also takes `--out <dir>` (default packages/plugin_sdk/docs-dist).
//                        `docs:gen:*` regenerate reference/<page>.md in place, or with `--check` exit 1 naming the page when
//                        the committed page differs. `test:docs` takes page filters (`guides/search`) and `--only structure`.
//                        `check:docs-lockstep` takes `--changed <repo path>...` (omitted: only the targets-version check).
//                        `check:docs-links`, `lint:docs-style` and `test:docs-a11y` read built pages with `--dist <dir>`
//                        where they work on HTML and on the Markdown source otherwise.
//   failures             exit non-zero and print `<page>:<line>` or the page, the item and the reason in one line
//   package              the SDK package ships docs-dist/ and the Markdown sources (DOCS_IN_PACKAGE)
//   CLI                  `golpo-plugin docs` prints the absolute path of the offline entry page, with no network

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../../..');
export const repoRoot = root;
export const DOCS_REL = 'docs/plugins';
export const DOCS_SRC = join(root, DOCS_REL);

/** npm scripts of packages/plugin_sdk that the docs tasks add; the task that adds each one is in the comment. */
export const SCRIPTS = {
  build: 'docs:build', // REF-702
  samples: 'test:docs', // REF-703 (structure check from REF-705)
  tutorial: 'test:tutorial', // REF-704
  genManifest: 'docs:gen:manifest', // REF-712
  genHost: 'docs:gen:host', // REF-713
  genEntryPoints: 'docs:gen:entry-points', // REF-714
  genErrors: 'docs:gen:errors', // REF-715
  troubleshooting: 'check:docs-troubleshooting', // REF-715
  genLimits: 'docs:gen:limits', // REF-716
  coverage: 'check:docs-coverage', // REF-720
  lockstep: 'check:docs-lockstep', // REF-721
  links: 'check:docs-links', // REF-721
  style: 'lint:docs-style', // REF-722
  a11y: 'test:docs-a11y', // REF-723
};

/** The generated reference pages and the script that regenerates each. */
export const GENERATED = [
  { page: 'reference/manifest.md', script: SCRIPTS.genManifest },
  { page: 'reference/host-api.md', script: SCRIPTS.genHost },
  { page: 'reference/entry-points.md', script: SCRIPTS.genEntryPoints },
  { page: 'reference/errors.md', script: SCRIPTS.genErrors },
  { page: 'reference/limits.md', script: SCRIPTS.genLimits },
];

export const CAPABILITY_GUIDES = ['search', 'source', 'account', 'metadata', 'progress-sync', 'texts'];

/** The page of each guide, relative to docs/plugins. */
export const PAGES = {
  tutorial: 'guides/getting-started.md',
  combined: 'guides/combined.md',
  security: 'guides/security.md',
  publishing: 'guides/publishing.md',
  troubleshooting: 'guides/troubleshooting.md',
  glossary: 'guides/glossary.md',
  limits: 'reference/limits.md',
  errors: 'reference/errors.md',
  manifest: 'reference/manifest.md',
  guide: (cap) => `guides/${cap}.md`,
};

/** The worked example of each capability guide (a complete plugin), relative to the repository root. */
export const EXAMPLE_DIRS = {
  search: 'docs/plugins/examples/search',
  source: 'docs/plugins/examples/source',
  account: 'docs/plugins/examples/account',
  metadata: 'docs/plugins/examples/metadata',
  'progress-sync': 'docs/plugins/examples/progress-sync',
  texts: 'plugins/org.golpo.gutenberg',
};

/** The six sections every capability guide has, as heading patterns (second-level headings). */
export const REQUIRED_SECTIONS = [
  { name: 'when to use it', pattern: /^when to use/i },
  { name: 'entry-point contract', pattern: /^(the )?entry[- ]point contract/i },
  { name: 'worked example', pattern: /^(a )?(complete )?worked example/i },
  { name: 'error handling', pattern: /^error handling/i },
  { name: 'testing', pattern: /^testing/i },
  { name: 'common mistakes', pattern: /^common mistakes/i },
];

/** Provisional inputs of the scenarios (REF-7xx adjust them here). */
export const CASES = {
  /** The five host error codes (host API section 5.2). */
  hostErrorCodes: ['auth-required', 'not-entitled', 'rate-limited', 'network', 'plugin-fault'],
  /** The manifest fields the manifest reference lists, from the manifest of tools/test/support/sdk.js plus the optional ones. */
  manifestFields: [
    'id', 'name', 'version', 'author', 'description', 'apiVersion', 'capabilities', 'permissions', 'permissions.network',
    'permissions.secureStorage', 'permissions.signIn', 'settings', 'bundle', 'bundle.file', 'bundle.sha256',
  ],
  /** Terms of art with a glossary entry (spec: plain-language style and glossary). */
  glossaryTerms: ['plugin', 'capability', 'manifest', 'descriptor', 'host API', 'sandbox', 'trust level', 'entry point', 'credit', 'content key'],
  /** What the sandbox forbids; each needs a reason and an alternative in the security page's table. */
  sandboxProhibitions: [/file ?system/i, /native code/i, /undeclared network|network/i, /dynamic code|eval/i, /timers?/i],
  /** The test name (in the example's own tests) of the refresh example of the account guide. */
  refreshTest: /expired[^\n]*refresh|refresh[^\n]*expired/i,
  /** The test name of the `contentKey` example of the source guide. */
  contentKeyTest: /content ?key/i,
  /** Review checklist heading. */
  checklistHeading: /^(publishing |review )?checklist|review checklist/i,
  /** The package listing must include these (npm pack --dry-run --json file paths). */
  docsInPackage: [/^docs-dist\/index\.html$/, /^docs[^/]*\/(plugins\/)?README\.md$/],
  /** A sentence much longer than any sensible limit. */
  overlongSentenceWords: 120,
  /** The host function added to the types in the coverage scenario. */
  undocumentedHostMember: 'zzUndocumentedHostFunction',
  /** The limit changed in the limits scenario: [group, key, new value]. */
  changedLimit: ['watchdog', 'pluginCpuBudgetMs', 2750],
  /** Where each npm script runs. */
  scriptsCwd: sdkDir,
};

// ---------------------------------------------------------------- per-scenario state

/** Per-scenario docs state on the world. */
export function ad(world) {
  world.authorDocs ??= { scratch: [] };
  return world.authorDocs;
}

After(function () {
  // scratch copies are removed by the world's cleanup only when they live in repoDir; ours are separate.
  for (const dir of this.authorDocs?.scratch ?? []) spawnSync('rm', ['-rf', dir]);
});

export const text = (r) => `${r.stdout ?? ''}${r.stderr ?? ''}`;

// ---------------------------------------------------------------- docs source and pages

/** Throws "docs ... not found" unless the docs source exists. `task` names the task that creates it. */
export function requireDocs(task = 'REF-702') {
  if (!existsSync(join(DOCS_SRC, 'README.md'))) {
    throw new Error(`documentation source not found: ${DOCS_SRC}/README.md does not exist (${task} scaffolds docs/plugins/)`);
  }
}

/** Reads a docs page (relative to docs/plugins) from `docsDir`; fails clearly when the page does not exist. */
export function readPage(rel, { docsDir = DOCS_SRC, task = 'a docs task' } = {}) {
  const file = join(docsDir, rel);
  if (!existsSync(file)) throw new Error(`docs page not found: ${file} does not exist (${task} writes it)`);
  return readFileSync(file, 'utf8');
}

export function listMarkdown(dir) {
  const out = [];
  const walk = (d) => {
    for (const name of readdirSync(d).sort()) {
      if (name === 'node_modules') continue;
      if (d === dir && name === 'publishing-the-sdk.md') continue; // the maintainer runbook is not a site page (REF-736)
      const p = join(d, name);
      if (statSync(p).isDirectory()) {
        if (name !== 'examples') walk(p);
      } else if (name.endsWith('.md')) out.push(p);
    }
  };
  walk(dir);
  return out;
}

/** Splits front matter from the body: { meta, body, bodyStartLine }. */
export function frontMatter(source) {
  const m = /^---\n([\s\S]*?)\n---\n/.exec(source);
  if (!m) return { meta: {}, body: source, bodyStartLine: 1 };
  const meta = {};
  for (const line of m[1].split('\n')) {
    const kv = /^([\w-]+):\s*"?([^"]*)"?\s*$/.exec(line);
    if (kv) meta[kv[1]] = kv[2];
  }
  return { meta, body: source.slice(m[0].length), bodyStartLine: m[0].split('\n').length };
}

/** Second-level sections of a page: [{ title, body }]. */
export function sections(source, level = 2) {
  const re = new RegExp(`^#{${level}}\\s+(.+?)\\s*#*\\s*$`, 'gm');
  const heads = [...source.matchAll(re)];
  return heads.map((h, i) => ({ title: h[1].replace(/[`*]/g, ''), body: source.slice(h.index + h[0].length, heads[i + 1]?.index ?? source.length) }));
}

/** Fenced blocks of a page: [{ info, code, line }] with the 1-based line of the opening fence. */
export function fencedBlocks(source) {
  const blocks = [];
  const lines = source.split('\n');
  for (let i = 0; i < lines.length; i++) {
    const open = /^(\s*)(`{3,}|~{3,})\s*(.*)$/.exec(lines[i]);
    if (!open) continue;
    const fence = open[2];
    let j = i + 1;
    while (j < lines.length && !lines[j].trimStart().startsWith(fence)) j++;
    blocks.push({ info: open[3].trim(), code: lines.slice(i + 1, j).join('\n'), line: i + 1 });
    i = j;
  }
  return blocks;
}

/** The prose of a page: no front matter, fenced blocks, inline code or HTML comments. */
export function prose(source) {
  return frontMatter(source)
    .body.replace(/^([ \t]*)(`{3,}|~{3,})[\s\S]*?^\1\2.*$/gm, '')
    .replace(/<!--[\s\S]*?-->/g, '')
    .replace(/`[^`\n]*`/g, '');
}

/** Rows of every Markdown table in `source`: arrays of trimmed cells (header rows included, separators dropped). */
export function tableRows(source) {
  const rows = [];
  for (const line of source.split('\n')) {
    if (!/^\s*\|.*\|\s*$/.test(line)) continue;
    if (/^\s*\|[\s:|-]+\|\s*$/.test(line)) continue;
    rows.push(line.trim().replace(/^\||\|$/g, '').split('|').map((c) => c.trim()));
  }
  return rows;
}

// ---------------------------------------------------------------- scratch repositories

/**
 * A scratch repository that mirrors what the docs tools expect around `docs/plugins`: a copy of the
 * docs, a copy of the SDK's `copy` subfolders (the rest of packages/plugin_sdk is symlinked) and
 * symlinks to the other packages and to plugins/. Returns { dir, docs } ; removed after the scenario.
 */
export function scratchRepo(world, { copy = [] } = {}) {
  requireDocs();
  const s = ad(world);
  const dir = mkdtempSync(join(tmpdir(), 'golpo-docs-'));
  s.scratch.push(dir);
  const docs = join(dir, DOCS_REL);
  mkdirSync(dirname(docs), { recursive: true });
  cpSync(DOCS_SRC, docs, { recursive: true });
  const sdk = join(dir, 'packages/plugin_sdk');
  mkdirSync(sdk, { recursive: true });
  for (const name of readdirSync(sdkDir)) {
    if (name === 'docs-dist') continue;
    if (copy.includes(name)) cpSync(join(sdkDir, name), join(sdk, name), { recursive: true });
    else symlinkSync(join(sdkDir, name), join(sdk, name));
  }
  for (const name of readdirSync(join(root, 'packages'))) {
    if (name !== 'plugin_sdk') symlinkSync(join(root, 'packages', name), join(dir, 'packages', name));
  }
  if (existsSync(join(root, 'plugins'))) symlinkSync(join(root, 'plugins'), join(dir, 'plugins'));
  s.repo = { dir, docs };
  return s.repo;
}

/** Writes a page into a scratch docs folder (relative to docs/plugins) with the usual front matter. */
export function writePage(docs, rel, body, { targets = '1.0' } = {}) {
  const file = join(docs, rel);
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, `---\ntitle: Scratch page\ntargets: "${targets}"\n---\n\n${body}`);
  return file;
}

// ---------------------------------------------------------------- commands

export function sdkScripts() {
  return JSON.parse(readFileSync(join(sdkDir, 'package.json'), 'utf8')).scripts ?? {};
}

/**
 * Runs an npm script of packages/plugin_sdk with arguments and records the result on the world.
 * Fails with "docs command not found" when the script does not exist yet.
 */
export function runScript(world, script, args = [], { env = {}, task } = {}) {
  if (!(script in sdkScripts())) {
    throw new Error(`docs command not found: packages/plugin_sdk has no npm script "${script}"${task ? ` (${task} adds it)` : ''}`);
  }
  const r = spawnSync('npm', ['run', '--silent', script, '--', ...args], { cwd: sdkDir, encoding: 'utf8', env: { ...process.env, ...env } });
  const result = { code: r.status ?? -1, stdout: r.stdout ?? '', stderr: r.stderr ?? '', script, args };
  ad(world).last = result;
  world.result = { code: result.code, stdout: result.stdout, stderr: result.stderr };
  return result;
}

export function expectOk(result, what) {
  assert.equal(result.code, 0, `${what ?? result.script} failed (exit ${result.code}):\n${text(result)}`);
}

export function expectFailure(result, what) {
  assert.notEqual(result.code, 0, `${what ?? result.script} should have failed but exited 0:\n${text(result)}`);
}

/** Runs `golpo-plugin <args>` (the SDK's CLI). */
export function cli(args, options = {}) {
  const r = spawnSync(process.execPath, [requireCli(), ...args], { encoding: 'utf8', ...options });
  return { code: r.status ?? -1, stdout: r.stdout ?? '', stderr: r.stderr ?? '' };
}

/** The validation error codes of the SDK (golpo-plugin validate), from its built manifest module. */
export async function validationCodes() {
  requireCli();
  const mod = await import(pathToFileURL(join(sdkDir, 'dist/manifest/index.js')).href);
  return Object.keys(mod.ERROR_CODES);
}

export const rel = (file) => relative(root, file);
export { basename, sdkDir };
