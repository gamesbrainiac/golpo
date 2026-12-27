// The guardrail on public text (`npm run check:docs-public`). The plugin docs, the built docs site and the SDK package
// are read by people outside the project, so none of them may hold:
//   - a ticket id: a prefix of tools/board/prefixes.json with a number;
//   - the name of a planning document or tool, or a reference into one ("design D4", "task 3.5");
//   - an internal decision, or a sentence that defers something to a later ticket;
//   - an absolute path of somebody's machine.
// Four callers use the same rules:
//   - this script, on docs/plugins/ and on the sources of everything the package ships;
//   - scripts/docs-check-site.mjs, on the built site (`make docs-site`);
//   - scripts/check-package.mjs and scripts/sdk-pack-check.mjs, on the files of the package;
//   - test/public-text.test.ts.
// docs/plugins/publishing-the-sdk.md is the maintainers' runbook. It is in neither the site nor the package, so it is
// not checked.
import { existsSync, readFileSync, readdirSync, statSync } from 'node:fs';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const packageRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const repoRoot = resolve(packageRoot, '../..');

/** Ticket prefix to the name of the change it belongs to. @type {Record<string, string>} */
const PREFIXES = JSON.parse(readFileSync(join(repoRoot, 'tools', 'board', 'prefixes.json'), 'utf8'));

/**
 * What public text may not hold. `why` completes "<text>: ...".
 * @type {readonly { readonly pattern: RegExp, readonly why: string }[]}
 */
export const RULES = [
  { pattern: new RegExp(`\\b(?:${Object.keys(PREFIXES).join('|')})-\\d+\\b`, 'gi'), why: 'an internal ticket id' },
  { pattern: new RegExp(`\\b(?:${Object.values(PREFIXES).join('|')})\\b`, 'gi'), why: 'the name of an internal plan' },
  { pattern: /\b(?:openspec|boardy|codegraph)\b/gi, why: 'the name of an internal tool' },
  { pattern: /\bdesign (?:of )?D\d+\b/gi, why: 'a reference into an internal design document' },
  { pattern: /\btasks? \d+\.\d+\b/gi, why: 'a reference to an internal task' },
  { pattern: /\b(?:board (?:task|agent)|task plan|(?:later|implementing) (?:harness )?tasks?|(?:its|the) task lands|deferred to task)\b/gi, why: 'a sentence about internal work' },
  { pattern: /\b(?:owner(?:'s)? decision|owner-(?:recorded|run)|golpo owner|decision of \d{4}-\d{2}-\d{2})\b/gi, why: 'an internal decision' },
  { pattern: /\bfirst milestone\b/gi, why: 'an internal milestone' },
  { pattern: /\bplugin specs\b|\(spec(?:\)|:)|\bspec "/gi, why: 'a reference to an internal specification' },
  { pattern: /(?<![\w.-])\/(?:Users|private\/tmp)\/(?!someone\b)\w[\w.-]*/g, why: 'a path of a local machine' },
];

/**
 * Text that a rule matches and that may stay. Each entry names one file (as the check prints it, without the
 * `docs/plugins/` or package folder), the exact matched text, and the reason a reader outside the project needs it.
 * An entry with no reason, or one that no longer matches anything, fails `npm run check:docs-public`.
 * @type {readonly { readonly file: string, readonly text: string, readonly reason: string }[]}
 */
export const EXCEPTIONS = [
  { file: 'src/docs/gen-limits-page.ts', text: '(spec)', reason: 'part of the name of a shared test case that the generator looks up; the page never shows it' },
  { file: 'src/docs/gen-limits-page.ts', text: '(spec:', reason: 'the pattern that removes this very wording from the generated page' },
  { file: 'src/docs/gen-limits-page.ts', text: 'Spec "', reason: 'the pattern that removes this very wording from the generated page' },
  { file: 'src/harness/mock-fetch.ts', text: '(spec:', reason: 'a function parameter named spec, not a reference to a document' },
];

/** Pages of docs/plugins/ that are neither in the site nor in the package. */
const MAINTAINER_PAGES = new Set(['publishing-the-sdk.md']);
const BINARY = /\.(?:wasm|png|jpe?g|gif|ico|woff2?)$/i;

/**
 * The source of a compiled file, so that an exception for `src/x.ts` also covers `dist/x.js` and `dist/x.d.ts`.
 * @param {string} name
 */
const sourceOf = (name) => name.replace(/^dist\/(.+?)(?:\.d)?\.[jt]s$/, 'src/$1.ts');

/** @param {string} text */
const decodeEntities = (text) => text.replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&');

/**
 * The problems of one file's text, as `<name>:<line>: "<text>" is <why>`. An HTML file is read with its entities
 * decoded. `used` collects the exceptions that matched.
 * @param {string} name
 * @param {string} text
 * @param {readonly { readonly file: string, readonly text: string, readonly reason: string }[]} [exceptions]
 * @param {Set<object>} [used]
 * @returns {string[]}
 */
export function scanText(name, text, exceptions = EXCEPTIONS, used = new Set()) {
  /** @type {string[]} */
  const problems = [];
  const source = sourceOf(name);
  text.split('\n').forEach((raw, index) => {
    const line = name.endsWith('.html') ? decodeEntities(raw) : raw;
    for (const { pattern, why } of RULES) {
      for (const match of line.matchAll(pattern)) {
        const exception = exceptions.find((e) => e.file === source && e.text === match[0]);
        if (exception !== undefined && exception.reason.trim() !== '') used.add(exception);
        else problems.push(`${name}:${index + 1}: "${match[0]}" is ${why}; readers outside the project cannot use it`);
      }
    }
  });
  return problems;
}

/**
 * Every file under `dir`, relative to it with posix separators, sorted.
 * @param {string} dir
 * @returns {string[]}
 */
function filesUnder(dir) {
  return readdirSync(dir, { withFileTypes: true, recursive: true })
    .filter((entry) => entry.isFile())
    .map((entry) => relative(dir, join(entry.parentPath, entry.name)).split('\\').join('/'))
    .filter((name) => !/(^|\/)node_modules\//.test(name))
    .sort();
}

/**
 * Scans the named text files under `dir`.
 * @param {string} dir
 * @param {readonly string[]} names
 * @param {Parameters<typeof scanText>[2]} [exceptions]
 * @param {Set<object>} [used]
 * @returns {string[]}
 */
export function scanFiles(dir, names, exceptions, used) {
  return names.filter((name) => !BINARY.test(name)).flatMap((name) => scanText(name, readFileSync(join(dir, name), 'utf8'), exceptions, used));
}

/**
 * The files of docs/plugins/ that a reader can meet: pages, fragments and the example plugins.
 * @param {string} docs
 */
export const publicDocs = (docs) => filesUnder(docs).filter((name) => !MAINTAINER_PAGES.has(name));

/** The sources of what the package ships (`dist/` is compiled from `src/`, `docs-dist/` and `docs-src/` from the docs). */
const SHIPPED = ['README.md', 'CHANGELOG.md', 'WALKTHROUGH.md', 'THIRD_PARTY_NOTICES.md', 'LICENSE', 'package.json', 'bin', 'engine/provenance.json', 'policy', 'schema', 'skills', 'src', 'templates', 'types'];

/**
 * @param {string} root the package folder
 * @returns {string[]}
 */
export function shippedSources(root) {
  return SHIPPED.flatMap((name) => {
    const path = join(root, name);
    if (!existsSync(path)) throw new Error(`${name} is listed as shipped but is not in ${root}`);
    return statSync(path).isDirectory() ? filesUnder(path).map((file) => `${name}/${file}`) : [name];
  });
}

/**
 * The whole source check: docs, shipped sources and the exception list itself.
 * @param {{ docs?: string, root?: string, exceptions?: typeof EXCEPTIONS }} [options]
 * @returns {{ files: number, problems: string[] }}
 */
export function checkPublicText({ docs = join(repoRoot, 'docs', 'plugins'), root = packageRoot, exceptions = EXCEPTIONS } = {}) {
  const used = new Set();
  const pages = publicDocs(docs);
  const sources = shippedSources(root);
  const problems = [
    ...scanFiles(docs, pages, exceptions, used).map((p) => `docs/plugins/${p}`),
    ...scanFiles(root, sources, exceptions, used).map((p) => `packages/plugin_sdk/${p}`),
  ];
  for (const e of exceptions) {
    if (e.reason.trim() === '') problems.push(`exception for "${e.text}" in ${e.file} has no reason`);
    else if (!used.has(e)) problems.push(`exception for "${e.text}" in ${e.file} matches nothing: remove it`);
  }
  return { files: pages.length + sources.length, problems };
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const { files, problems } = checkPublicText();
  if (problems.length > 0) {
    console.error(`${problems.join('\n')}\ncheck:docs-public: FAILED, ${problems.length} problem(s). Say what is true for the reader instead, or add a named exception with a reason in scripts/public-text.mjs.`);
    process.exit(1);
  }
  console.log(`check:docs-public: ${files} public files hold no internal ids, plans, decisions or local paths.`);
}
