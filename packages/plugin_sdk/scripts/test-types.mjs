// Type tests of the author-facing types in types/ (task 1.3 of add-reference-plugins).
//
//   node scripts/test-types.mjs        (npm run test:types)
//   node scripts/test-types.mjs --only texts   only the projects whose name contains `texts` (test/types-texts.test.ts, so
//                                      `npm test -- types` runs them; the full run still requires every project)
//
// Every directory under test-types/valid/ and test-types/wrong-shape/ is one program: its .ts and .d.ts
// files are compiled together with the SDK's types, under their own options (a project states what its
// manifest grants by merging into the global interface GolpoHostGrants in a .d.ts of its own).
//
//   valid/<name>/        must compile with no diagnostic at all, once with and once without
//                        exactOptionalPropertyTypes (authors use either).
//   wrong-shape/<name>/  every wrong use is marked with `// @wrong: <text>` on the line above it. The
//                        line below the marker MUST have a diagnostic whose message contains <text>, and
//                        no other line may have a diagnostic. A marker without its error, an error
//                        without a marker and a diagnostic about something else (a typo in the fixture)
//                        all fail the run. (Unlike @ts-expect-error, a marker also checks WHY it fails.)
//
// The run also fails when a directory has no source file, a wrong-shape file has no marker, or the
// expected set of valid projects is not there: a fixture cannot be skipped silently.
import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import ts from 'typescript';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const typesDir = join(root, 'types');
const fixtures = join(root, 'test-types');

// Valid projects that must exist: one per way a manifest can grant host members.
const REQUIRED_VALID = [
  'no-grants', 'network', 'secure-storage', 'account', 'all-grants', 'explicit-host',
  // definePlugin (task 1.4): the capabilities, the conformance plugin, and a pretend later minor.
  'define-search', 'define-network', 'define-account', 'define-secure-storage', 'define-metadata-progress',
  'define-texts', 'define-texts-gutenberg', 'define-texts-combined', 'define-all', 'define-pretend-minor',
  // API 1.1 `host.settings.secret` (task 1.6 of add-librivox-debrid).
  'settings-secret',
  // API 1.2 `preparing` option of a rate-limited error (task 7.2 of add-librivox-debrid).
  'preparing-detail',
];
const REQUIRED_WRONG = [
  'no-grants', 'network', 'account', 'secure-storage', 'all-grants',
  // definePlugin: undeclared capability and missing entry points, the declaration against the project's grants,
  // shapes of arguments and results, and use of a member of a later API minor.
  'define-gating', 'define-declaration', 'define-shapes', 'define-later-minor', 'define-texts',
  'settings-secret', 'preparing-detail', 'preparing-detail-shape',
];

const baseOptions = {
  target: ts.ScriptTarget.ES2022,
  lib: ['lib.es2022.d.ts'],
  module: ts.ModuleKind.ESNext,
  moduleResolution: ts.ModuleResolutionKind.Bundler,
  types: [],
  strict: true,
  noUncheckedIndexedAccess: true,
  noImplicitOverride: true,
  noEmit: true,
  // The types themselves are checked too: a broken .d.ts must fail, not be skipped.
  skipLibCheck: false,
  forceConsistentCasingInFileNames: true,
  isolatedModules: true,
  verbatimModuleSyntax: true,
  paths: {
    '@golpoaudio/plugin-sdk': [join(typesDir, 'index.d.ts')],
    '@golpoaudio/plugin-sdk/host': [join(typesDir, 'host.d.ts')],
    '@golpoaudio/plugin-sdk/contracts': [join(typesDir, 'contracts.d.ts')],
    '@golpoaudio/plugin-sdk/entry-points': [join(typesDir, 'entry-points.d.ts')],
    '@golpoaudio/plugin-sdk/plugin': [join(typesDir, 'index.d.ts')],
  },
};

function sourcesOf(dir) {
  const out = [];
  for (const entry of readdirSync(dir).sort()) {
    const path = join(dir, entry);
    if (statSync(path).isDirectory()) out.push(...sourcesOf(path));
    else if (entry.endsWith('.ts')) out.push(path);
  }
  return out;
}

const onlyAt = process.argv.indexOf('--only');
const only = onlyAt >= 0 ? (process.argv[onlyAt + 1] ?? '') : '';
if (onlyAt >= 0 && only === '') {
  console.error('--only needs a name fragment');
  process.exit(2);
}

function projectsOf(kind) {
  const dir = join(fixtures, kind);
  if (!existsSync(dir)) return [];
  return readdirSync(dir)
    .sort()
    .filter((name) => statSync(join(dir, name)).isDirectory() && name.includes(only))
    .map((name) => ({ name, dir: join(dir, name), files: sourcesOf(join(dir, name)) }));
}

function compile(files, extra) {
  const options = { ...baseOptions, ...extra, paths: baseOptions.paths };
  // index.d.ts is always part of the program, as an author's tsconfig `types` entry would make it, so
  // the global `host` exists even in a file that imports nothing.
  const rootNames = [join(typesDir, 'index.d.ts'), ...files];
  const program = ts.createProgram({ rootNames, options });
  const diagnostics = ts.getPreEmitDiagnostics(program);
  return diagnostics.map((d) => {
    const message = ts.flattenDiagnosticMessageText(d.messageText, '\n');
    if (d.file === undefined || d.start === undefined) {
      return { file: null, line: 0, code: d.code, message };
    }
    const { line } = d.file.getLineAndCharacterOfPosition(d.start);
    return { file: d.file.fileName, line: line + 1, code: d.code, message };
  });
}

// GOLPO_TYPES_VERBOSE=1 prints the whole message chain of a diagnostic (to pick the text of a marker).
const verbose = process.env.GOLPO_TYPES_VERBOSE === '1';
const show = (d) =>
  `${d.file === null ? '(global)' : relative(root, d.file)}:${d.line} TS${d.code} ${verbose ? d.message : d.message.split('\n')[0]}`;

const failures = [];
let validFiles = 0;
let validPrograms = 0;
let wrongFiles = 0;
let wrongCases = 0;

// --- valid ------------------------------------------------------------------
const valid = projectsOf('valid');
for (const name of REQUIRED_VALID.filter((n) => n.includes(only))) {
  if (!valid.some((p) => p.name === name)) failures.push(`valid/${name}: required project is missing`);
}
for (const project of valid) {
  if (project.files.length === 0) failures.push(`valid/${project.name}: no source file`);
  validFiles += project.files.filter((f) => !f.endsWith('.d.ts')).length;
  for (const exact of [true, false]) {
    validPrograms += 1;
    const found = compile(project.files, { exactOptionalPropertyTypes: exact });
    for (const d of found) {
      failures.push(`valid/${project.name} (exactOptionalPropertyTypes ${exact}): ${show(d)}`);
    }
  }
}

// --- wrong-shape ----------------------------------------------------------------
const wrong = projectsOf('wrong-shape');
for (const name of REQUIRED_WRONG.filter((n) => n.includes(only))) {
  if (!wrong.some((p) => p.name === name)) failures.push(`wrong-shape/${name}: required project is missing`);
}
const MARKER = /^\s*\/\/ @wrong: (.+?)\s*$/;
for (const project of wrong) {
  if (project.files.length === 0) failures.push(`wrong-shape/${project.name}: no source file`);
  const expected = []; // { file, line, text }
  for (const file of project.files) {
    if (file.endsWith('.d.ts')) continue;
    wrongFiles += 1;
    const lines = readFileSync(file, 'utf8').split('\n');
    let markers = 0;
    lines.forEach((text, index) => {
      const m = MARKER.exec(text);
      if (m === null) return;
      markers += 1;
      expected.push({ file, line: index + 2, text: m[1] });
    });
    if (markers === 0) failures.push(`${relative(root, file)}: no // @wrong marker`);
    wrongCases += markers;
  }
  const found = compile(project.files, { exactOptionalPropertyTypes: true });
  for (const e of expected) {
    const here = found.filter((d) => d.file === e.file && d.line === e.line);
    if (here.length === 0) {
      failures.push(`${relative(root, e.file)}:${e.line}: expected an error containing "${e.text}", got none`);
    } else if (!here.some((d) => d.message.includes(e.text))) {
      failures.push(
        `${relative(root, e.file)}:${e.line}: expected an error containing "${e.text}", got: ${here.map(show).join(' | ')}`,
      );
    }
  }
  for (const d of found) {
    const marked = expected.some((e) => e.file === d.file && e.line === d.line);
    if (!marked) failures.push(`wrong-shape/${project.name}: unexpected diagnostic ${show(d)}`);
  }
}

console.log(
  `type tests: ${valid.length} valid projects (${validFiles} files, ${validPrograms} programs), ` +
    `${wrong.length} wrong-shape projects (${wrongFiles} files, ${wrongCases} wrong uses)`,
);
if (failures.length > 0) {
  for (const f of failures) console.error(`FAIL ${f}`);
  console.error(`${failures.length} failure(s)`);
  process.exit(1);
}
console.log('type tests: PASS');
