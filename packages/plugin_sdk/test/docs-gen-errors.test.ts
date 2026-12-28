import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { ERROR_CODES } from '../src/manifest/errors.js';
import { GenError, runGenCli } from '../src/docs/gen-core.js';
import { checkTroubleshooting, headingsOf, runCheckTroubleshootingCli } from '../src/docs/check-troubleshooting.js';
import { errorsGenerator, generateErrorsPage, loadErrorCatalogue } from '../src/docs/gen-errors.js';
import { runDocsGenErrorsCli } from '../src/docs/gen-errors-cli.js';
import { generateEntryPointsPage } from '../src/docs/gen-entry-points.js';
import { generateHostPage } from '../src/docs/gen-host.js';
import { layoutFor } from '../src/docs/paths.js';
import { checkSamples } from '../src/docs/samples-check.js';
import { buildDocs } from '../src/docs/site.js';

const here = dirname(fileURLToPath(import.meta.url));
const sdkDir = resolve(here, '..');
const repoRoot = resolve(sdkDir, '..', '..');
const realDocs = join(repoRoot, 'docs', 'plugins');

// Every case loads the SDK types into a TypeScript program: allow for a loaded machine.
const SLOW = 120_000;
const PAGE = 'reference/errors.md';
const GUIDE = 'guides/troubleshooting.md';
const APP_DOC = 'packages/golpo_plugin_host/doc/host-api-v1.md';

let scratch: string;

beforeEach(() => {
  scratch = mkdtempSync(join(tmpdir(), 'golpo-docs-gen-errors-'));
});

afterEach(() => {
  rmSync(scratch, { recursive: true, force: true });
});

interface Repo {
  readonly docs: string;
  /** A file of the copied sources, by its path from the repository root. */
  readonly file: (path: string) => string;
}

/** A repository in a temporary folder with copies of every source of the page, and an empty docs/plugins. */
function repo(): Repo {
  const docs = join(scratch, 'docs', 'plugins');
  mkdirSync(docs, { recursive: true });
  const copy = (path: string): void => {
    mkdirSync(dirname(join(scratch, path)), { recursive: true });
    cpSync(join(repoRoot, path), join(scratch, path), { recursive: true });
  };
  copy('packages/plugin_sdk/types');
  copy('packages/plugin_sdk/policy/limits.json');
  copy('packages/plugin_sdk/src/manifest/errors.ts');
  copy('packages/plugin_sdk/src/manifest/allowlist.ts');
  copy('packages/plugin_sdk/src/manifest/error-help.json');
  copy(APP_DOC);
  return { docs, file: (path) => join(scratch, path) };
}

function edit(path: string, from: string, to: string): void {
  const text = readFileSync(path, 'utf8');
  if (!text.includes(from)) throw new Error(`${path} does not contain ${from}`);
  writeFileSync(path, text.replace(from, to));
}

interface Run {
  readonly code: number;
  readonly out: string;
  readonly err: string;
}

function run(args: readonly string[], docs: string): Run {
  let out = '';
  let err = '';
  const code = runDocsGenErrorsCli(args, { docs }, (t) => (out += t), (t) => (err += t));
  return { code, out, err };
}

const rowOf = (text: string, name: string): string[] | undefined => {
  const line = text.split('\n').find((candidate) => candidate.startsWith(`| \`${name}\` |`));
  return line?.slice(1, line.lastIndexOf('|')).split('|').map((cell) => cell.trim());
};

/** The row of the table "Code, A plugin may set, Only the host sets" for a code. */
const whoRow = (text: string, name: string): string[] | undefined =>
  text
    .split('\n')
    .filter((line) => line.startsWith(`| \`${name}\` |`))
    .map((line) => line.slice(1, line.lastIndexOf('|')).split('|').map((cell) => cell.trim()))
    .find((cells) => cells.length === 3);

describe('the error code reference generator', () => {
  it('writes the same page every time, with no date and no path of the machine', () => {
    const { docs } = repo();
    const first = generateErrorsPage(layoutFor(docs));
    expect(generateErrorsPage(layoutFor(docs))).toBe(first);
    expect(first).not.toContain(scratch);
    expect(first).not.toMatch(/\d{4}-\d{2}-\d{2}/);
    expect(first.endsWith('\n')).toBe(true);
    expect(first.endsWith('\n\n')).toBe(false);
  }, SLOW);

  it('writes front matter, a notice naming the sources, and the two families in order', () => {
    const { docs } = repo();
    const text = generateErrorsPage(layoutFor(docs));
    expect(text.startsWith('---\ntitle: Error code reference\ntargets: "1.3"\n---\n\n# Error code reference\n')).toBe(true);
    expect(text).toContain('by `npm run docs:gen:errors`');
    const at = (heading: string): number => text.indexOf(`\n${heading}\n`);
    expect(at('## Run-time error codes')).toBeGreaterThan(0);
    expect(at('## Validation error codes')).toBeGreaterThan(at('## Run-time error codes'));
    expect(text).toContain('(host-api.md#hostpluginerror)');
  }, SLOW);

  it('lists the five run-time codes with the host behaviour of the app document, in the order of the types', () => {
    const { docs } = repo();
    const text = generateErrorsPage(layoutFor(docs));
    const codes = ['auth-required', 'not-entitled', 'rate-limited', 'network', 'plugin-fault'];
    const lines = text.split('\n');
    const at = codes.map((name) => lines.findIndex((line) => line.startsWith(`| \`${name}\` | `)));
    expect(at.every((index) => index > 0)).toBe(true);
    expect([...at].sort((a, b) => a - b)).toEqual(at);
    expect(rowOf(text, 'auth-required')?.[1]).toBe('The account is shown as needing sign-in. Not a fault');
    expect(rowOf(text, 'plugin-fault')?.[1]).toContain('It counts toward suspension');
    expect(text).toContain('toward suspension and no other code. It suspends a plugin after 5 faults within 10 minutes');
  }, SLOW);

  it('says which reasons a plugin may set and which only the host sets, and the retry rules', () => {
    const { docs } = repo();
    const text = generateErrorsPage(layoutFor(docs));
    expect(whoRow(text, 'auth-required')?.slice(1)).toEqual(['`cancelled`', '`sign-in-unavailable`, `sign-in-during-acquire`']);
    expect(whoRow(text, 'not-entitled')?.slice(1)).toEqual(['`not-found`', 'none']);
    expect(whoRow(text, 'rate-limited')?.slice(1)).toEqual([
      'none',
      '`secure-storage-locked`, `queue-full`, `queue-wait`, `back-off`, `sign-in-busy`',
    ]);
    expect(whoRow(text, 'network')?.[1]).toBe('none');
    expect(whoRow(text, 'plugin-fault')?.[1]).toBe('none');
    expect(whoRow(text, 'plugin-fault')?.[2]).toContain('`exception`');
    // Retry hint: honoured for rate-limited only.
    expect(rowOf(text, 'rate-limited')?.[3]).toBe('Honoured.');
    expect(rowOf(text, 'network')?.[3]).toBe('Ignored.');
    expect(text).toContain('Seconds before the host calls the same entry point again');
    expect(text).toContain('- `maxPluginRetryAfterSeconds`: 3600 seconds');
    // The reasons of every code, with who sets them.
    expect(rowOf(text, 'cancelled')).toEqual(['`cancelled`', 'Plugin or host', 'The user closed the sign-in sheet, or the call ended while it was open']);
    expect(rowOf(text, 'not-found')?.[1]).toBe('Plugin or host');
    expect(rowOf(text, 'not-found')?.[2]).toBe('The store no longer lists the title');
    expect(rowOf(text, 'output-limit')?.[1]).toBe('Host only');
    expect(text).toContain('A thrown `plugin-fault` is not kept as it is');
  }, SLOW);

  it('lists every validation code once, with its meaning, fix and the app message, and the network problems', () => {
    const { docs } = repo();
    const text = generateErrorsPage(layoutFor(docs));
    for (const name of Object.keys(ERROR_CODES)) {
      const row = rowOf(text, name);
      expect(row, name).toBeDefined();
      expect(row?.length, name).toBe(4);
      expect(row?.every((cell) => cell !== ''), name).toBe(true);
      expect(text.split('\n').filter((line) => line.startsWith(`| \`${name}\` |`)), name).toHaveLength(1);
    }
    expect(rowOf(text, 'manifest.missing-field')?.[3]).toBe(ERROR_CODES['manifest.missing-field']);
    expect(text).toContain('### Codes that start with `manifest.`');
    expect(text).toContain('### Codes that start with `package.`');
    expect(rowOf(text, 'ip-literal')?.[1]).toBe('The entry is an IP address; declare a host name.');
  }, SLOW);

  it('lists exactly the validation codes of the shared vectors, which are the app\'s', () => {
    const vectors = ['manifest.json', 'package.json'].map((name) => readFileSync(join(repoRoot, 'tools', 'plugin-fixtures', 'vectors', name), 'utf8'));
    const used = new Set(vectors.flatMap((text) => [...text.matchAll(/"((?:manifest|package)\.[a-z-]+)"/g)].map((match) => match[1] ?? '')));
    used.delete('manifest.json');
    const { docs } = repo();
    const catalogue = loadErrorCatalogue(layoutFor(docs));
    expect(catalogue.validation.map((entry) => entry.name).sort()).toEqual([...used].sort());
    expect(catalogue.validation.map((entry) => entry.name)).toEqual(Object.keys(ERROR_CODES));
  }, SLOW);

  it('fails, naming the code, when a run-time code is added to the types without behaviour text', () => {
    const { docs, file } = repo();
    edit(file('packages/plugin_sdk/types/host.d.ts'), "  | 'plugin-fault';", "  | 'plugin-fault'\n  | 'quota-exceeded';");
    edit(file('packages/plugin_sdk/types/host.d.ts'), "  readonly 'plugin-fault': PluginFaultReason;", "  readonly 'plugin-fault': PluginFaultReason;\n  readonly 'quota-exceeded': NetworkReason;");
    expect(() => generateErrorsPage(layoutFor(docs))).toThrow(GenError);
    expect(() => generateErrorsPage(layoutFor(docs))).toThrow(/no overload for the code quota-exceeded/);
  }, SLOW);

  it('fails when a code of the types has no row in the app document', () => {
    const { docs, file } = repo();
    edit(file(APP_DOC), '| `network` | The plugin could not reach its service. Not a fault |\n', '');
    expect(() => generateErrorsPage(layoutFor(docs))).toThrow(/the code network has no row in packages\/golpo_plugin_host\/doc\/host-api-v1\.md 5\.2/);
  }, SLOW);

  it('fails when the app document describes a code or a reason the types lack', () => {
    const { docs, file } = repo();
    edit(file(APP_DOC), '| `network` | The plugin could not', '| `bogus` | Something. Not a fault |\n| `network` | The plugin could not');
    expect(() => generateErrorsPage(layoutFor(docs))).toThrow(/5\.2 describes bogus/);
    const other = repo2();
    edit(other.file(APP_DOC), '| `aborted` |', '| `abandoned` | Gone |\n| `aborted` |');
    expect(() => generateErrorsPage(layoutFor(other.docs))).toThrow(/network reason abandoned, which is not in the types/);
  }, SLOW);

  it('fails when a reason of the types has no meaning in the app document', () => {
    const { docs, file } = repo();
    edit(file(APP_DOC), '| `aborted` | The request was cancelled |\n', '');
    expect(() => generateErrorsPage(layoutFor(docs))).toThrow(/the reason aborted of network has no meaning/);
  }, SLOW);

  it('fails, naming the code, when a validation code is added without a meaning and fix', () => {
    const { docs, file } = repo();
    edit(file('packages/plugin_sdk/src/manifest/errors.ts'), "  'package.bundle-missing':", "  'package.brand-new': 'A new problem.',\n  'package.bundle-missing':");
    expect(() => generateErrorsPage(layoutFor(docs))).toThrow(/the validation code package\.brand-new has no entry in packages\/plugin_sdk\/src\/manifest\/error-help\.json/);
  }, SLOW);

  it('fails for a help entry with no fix, an entry without a code and a duplicate code', () => {
    const { docs, file } = repo();
    const helpPath = file('packages/plugin_sdk/src/manifest/error-help.json');
    const original = readFileSync(helpPath, 'utf8');
    const help = JSON.parse(original) as Record<string, { meaning: string; fix: string }>;
    writeFileSync(helpPath, JSON.stringify({ ...help, 'package.too-large': { meaning: 'Too big.', fix: '' } }));
    expect(() => generateErrorsPage(layoutFor(docs))).toThrow(/package\.too-large needs a non-empty "meaning" and "fix"/);
    writeFileSync(helpPath, JSON.stringify({ ...help, 'package.ghost': { meaning: 'x', fix: 'y' } }));
    expect(() => generateErrorsPage(layoutFor(docs))).toThrow(/describes package\.ghost, which is not in ERROR_CODES/);
    writeFileSync(helpPath, original);
    edit(file('packages/plugin_sdk/src/manifest/errors.ts'), "  'package.too-large':", "  'package.unreadable': 'again',\n  'package.too-large':");
    expect(() => generateErrorsPage(layoutFor(docs))).toThrow(/ERROR_CODES in packages\/plugin_sdk\/src\/manifest\/errors\.ts lists package\.unreadable twice/);
  }, SLOW);

  it('fails when a source is missing', () => {
    const { docs, file } = repo();
    rmSync(file(APP_DOC));
    expect(() => generateErrorsPage(layoutFor(docs))).toThrow(/host-api-v1\.md not found/);
  }, SLOW);

  it('does not change the other two generated pages', () => {
    const real = layoutFor(realDocs);
    expect(readFileSync(join(realDocs, 'reference', 'host-api.md'), 'utf8')).toBe(generateHostPage(real));
    expect(readFileSync(join(realDocs, 'reference', 'entry-points.md'), 'utf8')).toBe(generateEntryPointsPage(real));
  }, SLOW);
});

/** A second copy of the repository (the cases above change one copy, and some need two). */
function repo2(): Repo {
  const docs = join(scratch, 'second', 'docs', 'plugins');
  mkdirSync(docs, { recursive: true });
  const copy = (path: string): void => {
    mkdirSync(dirname(join(scratch, 'second', path)), { recursive: true });
    cpSync(join(repoRoot, path), join(scratch, 'second', path), { recursive: true });
  };
  for (const path of [
    'packages/plugin_sdk/types',
    'packages/plugin_sdk/policy/limits.json',
    'packages/plugin_sdk/src/manifest/errors.ts',
    'packages/plugin_sdk/src/manifest/allowlist.ts',
    'packages/plugin_sdk/src/manifest/error-help.json',
    APP_DOC,
  ]) {
    copy(path);
  }
  return { docs, file: (path) => join(scratch, 'second', path) };
}

describe('npm run docs:gen:errors', () => {
  it('writes the page, and --check passes on it', () => {
    const { docs } = repo();
    expect(run([`--docs=${docs}`], docs)).toEqual({ code: 0, out: `wrote ${PAGE}\n`, err: '' });
    expect(readFileSync(join(docs, PAGE), 'utf8')).toBe(generateErrorsPage(layoutFor(docs)));
    expect(run(['--docs', docs, '--check'], docs)).toEqual({ code: 0, out: `${PAGE}: up to date\n`, err: '' });
  }, SLOW);

  it('--check fails after a hand edit and names the page and the command', () => {
    const { docs } = repo();
    run([`--docs=${docs}`], docs);
    edit(join(docs, PAGE), 'Error code reference\n\n>', 'Error code reference (edited)\n\n>');
    const result = run([`--docs=${docs}`, '--check'], docs);
    expect(result.code).toBe(1);
    expect(result.err).toContain(`${PAGE}: generated content is out of date; run npm run docs:gen:errors\n`);
    expect(result.out).toBe('');
  }, SLOW);

  it('--check fails after a code is added in a temporary copy of the sources, and passes after regeneration', () => {
    const { docs, file } = repo();
    run([`--docs=${docs}`], docs);
    const helpPath = file('packages/plugin_sdk/src/manifest/error-help.json');
    const help = JSON.parse(readFileSync(helpPath, 'utf8')) as Record<string, unknown>;
    writeFileSync(helpPath, JSON.stringify({ ...help, 'package.brand-new': { meaning: 'A new problem.', fix: 'Fix it.' } }));
    edit(file('packages/plugin_sdk/src/manifest/errors.ts'), "  'package.bundle-missing':", "  'package.brand-new': 'A new problem.',\n  'package.bundle-missing':");
    expect(run([`--docs=${docs}`, '--check'], docs).code).toBe(1);
    expect(run([`--docs=${docs}`], docs).code).toBe(0);
    expect(readFileSync(join(docs, PAGE), 'utf8')).toContain('| `package.brand-new` | A new problem. | Fix it. | A new problem. |');
    expect(run([`--docs=${docs}`, '--check'], docs).code).toBe(0);
  }, SLOW);

  it('--check fails after the host behaviour changes in the app document', () => {
    const { docs, file } = repo();
    run([`--docs=${docs}`], docs);
    edit(file(APP_DOC), 'The account is shown as needing sign-in. Not a fault', 'The account is shown as signed out. Not a fault');
    expect(run([`--docs=${docs}`, '--check'], docs).code).toBe(1);
  }, SLOW);

  it('stops with exit 1 and the page name when the sources are broken', () => {
    const { docs, file } = repo();
    edit(file(APP_DOC), '| `network` | The plugin could not reach its service. Not a fault |\n', '');
    const result = run([`--docs=${docs}`], docs);
    expect(result.code).toBe(1);
    expect(result.err.startsWith(`${PAGE}: the code network has no row in`)).toBe(true);
    expect(existsSync(join(docs, PAGE))).toBe(false);
  }, SLOW);

  it('exits 2 for bad arguments, and --help succeeds', () => {
    const { docs } = repo();
    expect(run(['--nope'], docs).code).toBe(2);
    expect(run(['--docs'], docs).code).toBe(2);
    expect(runGenCli(errorsGenerator, ['--help'], { docs: 'x' }, () => undefined, () => undefined)).toBe(0);
  });
});

describe('the committed error code reference', () => {
  it('is what the generator makes now (the drift check)', () => {
    const result = run(['--check'], realDocs);
    expect(result.err).toBe('');
    expect(result.code).toBe(0);
  }, SLOW);

  it('passes the docs build and the sample checker', async () => {
    const { docs } = repo();
    writeFileSync(join(docs, 'README.md'), '---\ntitle: Index\ntargets: "1.0"\n---\n\n# Index\n\nSee [the host API](reference/host-api.md) and [the errors](reference/errors.md).\n');
    cpSync(join(realDocs, 'reference', 'host-api.md'), join(docs, 'reference', 'host-api.md'), { recursive: true });
    expect(run([`--docs=${docs}`], docs).code).toBe(0);
    const built = buildDocs({ docsDir: docs, outDir: join(scratch, 'out') });
    expect(built.diagnostics).toEqual([]);
    expect(built.ok).toBe(true);
    const samples = await checkSamples({ docsDir: docs, pages: [], verbose: false });
    expect(samples.problems).toEqual([]);
    const real = await checkSamples({ docsDir: realDocs, pages: ['reference/errors'], verbose: false });
    expect(real.problems).toEqual([]);
  }, SLOW);

  it('links only to anchors that exist', () => {
    const errors = readFileSync(join(realDocs, PAGE), 'utf8');
    const host = readFileSync(join(realDocs, 'reference', 'host-api.md'), 'utf8');
    expect(host).toContain('\n## `host.PluginError`\n');
    expect(errors).toContain('(host-api.md#hostpluginerror)');
    expect(readFileSync(join(realDocs, 'reference', 'entry-points.md'), 'utf8')).toContain('(errors.md#run-time-error-codes)');
    expect(host).toContain('(errors.md#run-time-error-codes)');
    expect(errors).toContain('\n## Run-time error codes\n');
  });
});

describe('the troubleshooting coverage check', () => {
  const guideWith = (names: readonly string[], extra = ''): string =>
    `---\ntitle: Troubleshooting\ntargets: "1.0"\n---\n\n# Troubleshooting\n\n${names.map((name) => `### \`${name}\`\n\nFix it: change the thing.\n`).join('\n')}\n${extra}`;

  const allCodes = (docs: string): string[] => {
    const catalogue = loadErrorCatalogue(layoutFor(docs));
    return [...catalogue.validation.map((entry) => entry.name), ...catalogue.runtime.map((entry) => entry.name)];
  };

  function runCheck(docs: string, ...args: string[]): Run {
    let out = '';
    let err = '';
    const code = runCheckTroubleshootingCli([`--docs=${docs}`, ...args], { docs }, (t) => (out += t), (t) => (err += t));
    return { code, out, err };
  }

  function withGuide(text: string | undefined): string {
    const { docs } = repo();
    if (text !== undefined) {
      mkdirSync(join(docs, 'guides'), { recursive: true });
      writeFileSync(join(docs, GUIDE), text);
    }
    return docs;
  }

  it('passes with a notice while the guide does not exist, and fails with --require', () => {
    const docs = withGuide(undefined);
    const result = runCheck(docs);
    expect(result.code).toBe(0);
    expect(result.out).toContain(`${GUIDE}: not written yet`);
    expect(result.out).toContain('22 validation codes and 5 run-time error codes');
    expect(result.err).toBe('');
    const required = runCheck(docs, '--require');
    expect(required.code).toBe(1);
    expect(required.err).toContain(`${GUIDE}: the troubleshooting guide does not exist`);
  }, SLOW);

  it('passes when every code has an entry', () => {
    const { docs } = repo();
    mkdirSync(join(docs, 'guides'), { recursive: true });
    writeFileSync(join(docs, GUIDE), guideWith(allCodes(docs)));
    const result = runCheck(docs);
    expect(result).toEqual({ code: 0, out: `${GUIDE}: every one of the 22 validation codes and 5 run-time error codes has an entry, and no entry is stale\n`, err: '' });
  }, SLOW);

  it('fails naming each code that has no entry', () => {
    const { docs } = repo();
    mkdirSync(join(docs, 'guides'), { recursive: true });
    const names = allCodes(docs).filter((name) => name !== 'manifest.missing-field' && name !== 'network');
    writeFileSync(join(docs, GUIDE), guideWith(names));
    const result = runCheck(docs);
    expect(result.code).toBe(1);
    expect(result.err).toContain(`${GUIDE}: no entry for the error code manifest.missing-field`);
    expect(result.err).toContain(`${GUIDE}: no entry for the error code network`);
    expect(result.err.trim().split('\n')).toHaveLength(2);
  }, SLOW);

  it('does not count a code that is only in the text, in a table of another page, in a code block or without backticks', () => {
    const { docs } = repo();
    mkdirSync(join(docs, 'guides'), { recursive: true });
    const names = allCodes(docs).filter((name) => name !== 'package.too-large');
    const extra = '\nThe code package.too-large is described elsewhere.\n\n| `package.too-large` | in a table |\n\n```text\n### `package.too-large`\n```\n\n### package.too-large without backticks\n';
    writeFileSync(join(docs, GUIDE), guideWith(names, extra));
    const result = runCheck(docs);
    expect(result.code).toBe(1);
    expect(result.err).toContain('no entry for the error code package.too-large');
  }, SLOW);

  it('accepts a heading that has more words than the code', () => {
    const { docs } = repo();
    mkdirSync(join(docs, 'guides'), { recursive: true });
    const names = allCodes(docs).filter((name) => name !== 'package.too-large');
    writeFileSync(join(docs, GUIDE), guideWith(names, '## The package is too big (`package.too-large`)\n\nRemove files. Fix the size.\n'));
    expect(runCheck(docs).code).toBe(0);
  }, SLOW);

  it('fails, with the line, for an entry whose code no longer exists', () => {
    const { docs } = repo();
    mkdirSync(join(docs, 'guides'), { recursive: true });
    const text = guideWith([...allCodes(docs), 'manifest.long-gone']);
    writeFileSync(join(docs, GUIDE), text);
    const line = text.split('\n').findIndex((candidate) => candidate === '### `manifest.long-gone`') + 1;
    const result = runCheck(docs);
    expect(result.code).toBe(1);
    expect(result.err).toBe(`${GUIDE}:${line}: the entry for \`manifest.long-gone\` is stale: the error code reference has no such code\n`);
  }, SLOW);

  it('does not take a file name or an ordinary heading for a stale entry', () => {
    const { docs } = repo();
    mkdirSync(join(docs, 'guides'), { recursive: true });
    writeFileSync(join(docs, GUIDE), guideWith(allCodes(docs), '## Edit `manifest.json`\n\n## Read the log\n\n### `host.fetch`\n\n### `cancelled`\n'));
    expect(runCheck(docs).code).toBe(0);
  }, SLOW);

  it('fails for a stale run-time code written as a whole-heading entry', () => {
    const { docs } = repo();
    mkdirSync(join(docs, 'guides'), { recursive: true });
    writeFileSync(join(docs, GUIDE), guideWith([...allCodes(docs), 'quota-exceeded']));
    const result = runCheck(docs);
    expect(result.code).toBe(1);
    expect(result.err).toContain('the entry for `quota-exceeded` is stale');
  }, SLOW);

  it('follows the codes of the sources: a new code needs an entry', () => {
    const { docs, file } = repo();
    mkdirSync(join(docs, 'guides'), { recursive: true });
    writeFileSync(join(docs, GUIDE), guideWith(allCodes(docs)));
    expect(runCheck(docs).code).toBe(0);
    const helpPath = file('packages/plugin_sdk/src/manifest/error-help.json');
    const help = JSON.parse(readFileSync(helpPath, 'utf8')) as Record<string, unknown>;
    writeFileSync(helpPath, JSON.stringify({ ...help, 'package.brand-new': { meaning: 'A new problem.', fix: 'Fix it.' } }));
    edit(file('packages/plugin_sdk/src/manifest/errors.ts'), "  'package.bundle-missing':", "  'package.brand-new': 'A new problem.',\n  'package.bundle-missing':");
    const result = runCheck(docs);
    expect(result.code).toBe(1);
    expect(result.err).toContain('no entry for the error code package.brand-new');
  }, SLOW);

  it('reports a source problem as exit 1, and bad arguments as exit 2', () => {
    const { docs, file } = repo();
    rmSync(file('packages/plugin_sdk/src/manifest/error-help.json'));
    const result = runCheck(docs);
    expect(result.code).toBe(1);
    expect(result.err).toContain('cannot read the error codes');
    expect(runCheck(docs, '--nope').code).toBe(2);
    expect(runCheckTroubleshootingCli(['--docs'], { docs }, () => undefined, () => undefined)).toBe(2);
    expect(runCheckTroubleshootingCli(['--help'], { docs }, () => undefined, () => undefined)).toBe(0);
  }, SLOW);

  it('passes on the repository docs today (the guide is written by a later task)', () => {
    const result = checkTroubleshooting(layoutFor(realDocs));
    expect(result.problems).toEqual([]);
    expect(result.counts).toEqual({ runtime: 5, validation: Object.keys(ERROR_CODES).length });
  }, SLOW);

  it('reads headings outside code fences only', () => {
    const text = '# Title\n\n## One\n\n```md\n## Two\n```\n\n~~~\n### Three\n~~~\n\n#### Four ####\n';
    expect(headingsOf(text)).toEqual([
      { line: 3, text: 'One' },
      { line: 13, text: 'Four' },
    ]);
  });
});
