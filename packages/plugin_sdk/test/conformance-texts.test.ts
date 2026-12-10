// The `texts` conformance suite (TXT-403, add-companion-texts 4.3): the reference texts-only plugin passes every
// check through the suite API and the CLI, and each deliberately broken variant of it fails (or warns on) the
// expected check with the expected message. The shared contract vectors of the texts contracts are all consumed.
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import { runAsync } from '../src/cli.js';
import {
  type CheckResult,
  ConformanceConfigError,
  type ConformanceReport,
  loadConformanceConfig,
  parseConformanceConfig,
  runConformance,
} from '../src/conformance/index.js';
import { validateTextDownloadDescriptor, validateTextSearchResult } from '../src/contracts/index.js';
import { PluginFault } from '../src/harness/engine.js';
import { loadFixtureDir } from '../src/harness/fixtures.js';
import { MockHost } from '../src/harness/mock-host.js';
import { checkManifestFile } from '../src/commands/validate.js';
import { DomainAllowlist } from '../src/manifest/allowlist.js';
import { getLimits } from '../src/policy/limits.js';
import { casesOf, loadVectors } from '../src/testing/vectors.js';
import { editSource, TEXTS_REFERENCE_DIR, textsReferenceSource, type TextsProjectOptions, writeTextsProject } from './support/texts-project.js';

interface Outcome {
  readonly code: number;
  readonly out: string;
  readonly err: string;
  readonly report: ConformanceReport | undefined;
}

/** `golpo-plugin test --conformance <dir>` through the real CLI entry. */
async function conformance(dir: string, ...extra: string[]): Promise<Outcome> {
  let out = '';
  let err = '';
  const code = await runAsync(['test', '--conformance', '--no-build', dir, ...extra], { out: (t) => (out += t), err: (t) => (err += t) });
  const report = extra.includes('--json') && out.startsWith('{') ? (JSON.parse(out) as ConformanceReport) : undefined;
  return { code, out, err, report };
}

const run = (options: TextsProjectOptions = {}): Promise<Outcome> => conformance(writeTextsProject(options), '--json');

const byId = (report: ConformanceReport | undefined, id: string): CheckResult => {
  const check = report?.checks.find((c) => c.id === id);
  if (check === undefined) throw new Error(`no check ${id} in ${report?.checks.map((c) => c.id).join(', ') ?? 'no report'}`);
  return check;
};

const text = (c: CheckResult): string => [...c.details, ...c.warnings].join('\n');

const TEXTS_CHECKS = [
  'texts.entry-points',
  'texts.result-shape',
  'texts.error-taxonomy',
  'texts.limits',
  'texts.paging',
  'texts.stable-ids',
  'texts.dropped-items',
  'texts.format-request',
  'texts.fresh-descriptor',
  'texts.rate-limit',
];

/** The files of the extra fixtures a variant needs when it asks the catalogue for another URL than the reference. */
const fixtureFile = (fixtures: unknown[]): Record<string, string> => ({ 'fixtures/extra.json': JSON.stringify({ format: 1, fixtures }) });
const json = (status: number, body: unknown) => ({ status, headers: { 'content-type': 'application/json' }, body: { json: body } });
const download = (id: string, format: string, status = 200) => ({
  request: { method: 'GET', url: `https://catalogue.example.org/api/texts/${id}/download?format=${format}` },
  response: status === 200 ? json(200, { url: `https://files.example.org/texts/${id}.${format}`, size: 1000 }) : json(status, { error: 'no' }),
});

/** The `expect` of the first error scenario of `conformance.json` (the rate-limited searchTexts). */
const firstExpect = (config: Record<string, unknown>): Record<string, unknown> => {
  const first = (config['errors'] as { expect: Record<string, unknown> }[])[0];
  if (first === undefined) throw new Error('the reference conformance.json has no error scenario');
  return first.expect;
};

const RATE_LIMIT_LINE = "throw host.PluginError('rate-limited', 'The catalogue is busy', { retryAfterSeconds: wait > 0 ? wait : undefined });";

describe('the reference texts plugin', () => {
  it('passes every texts check, through the CLI, with no other capability checked', async () => {
    const result = await run();
    expect(result.err).toBe('');
    expect(result.code).toBe(0);
    const report = result.report as ConformanceReport;
    expect(report.ok).toBe(true);
    expect(report.plugin).toEqual({ id: 'test.texts.reference', version: '1.0.0' });
    expect(report.capabilities).toEqual(['texts']);
    expect(report.checks.map((c) => c.id)).toEqual(['bundle.load', ...TEXTS_CHECKS, 'bundle.fixtures', 'bundle.host-members']);
    const notPassing = report.checks.filter((c) => c.status !== 'pass' || c.warnings.length > 0);
    expect(notPassing, JSON.stringify(notPassing, null, 2)).toEqual([]);
    expect(report.summary).toEqual({ passed: 13, failed: 0, skipped: 0, warnings: 0 });
    expect(report.checks.filter((c) => /^(search|source|account|metadata|progress-sync)\./.test(c.id))).toEqual([]);
  });

  it('reports what each check saw', async () => {
    const { report } = await run();
    expect(text(byId(report, 'texts.paging'))).toContain('followed 2 pages');
    expect(text(byId(report, 'texts.stable-ids'))).toContain('2 text id(s) identical across two calls');
    expect(text(byId(report, 'texts.dropped-items'))).toContain('all 2 item(s) kept');
    expect(text(byId(report, 'texts.format-request'))).toContain('reported not-entitled reason not-found');
    expect(text(byId(report, 'texts.rate-limit'))).toContain('rate-limited, the app stops calling searchTexts for 7 s');
    expect(text(byId(report, 'texts.error-taxonomy'))).toContain('reported rate-limited as the scenario expects');
    expect(text(byId(report, 'texts.fresh-descriptor'))).toContain('epub of t1');
    expect(text(byId(report, 'bundle.fixtures'))).toContain('all answered by fixtures');
  });

  it('prints a readable report and exits 0', async () => {
    const result = await conformance(writeTextsProject());
    expect(result.code).toBe(0);
    expect(result.out).toMatch(/^Conformance of test\.texts\.reference 1\.0\.0: texts\n/);
    expect(result.out).toContain('PASS  texts.format-request');
    expect(result.out).toMatch(/Conformant: 13 passed, 0 failed, 0 skipped, 0 warnings\n$/);
  });

  it('passes through the suite API as well, with the same report', async () => {
    const dir = writeTextsProject();
    const checked = checkManifestFile(dir, process.cwd());
    const manifest = checked.manifest;
    if (manifest === undefined) throw new Error('the reference manifest is invalid');
    const report = await runConformance(
      { manifest, bundle: readFileSync(join(dir, 'plugin.js')) },
      { config: loadConformanceConfig(join(dir, 'conformance.json'), true), fixturesDir: join(dir, 'fixtures') },
    );
    expect(report.ok).toBe(true);
    expect(report.checks.filter((c) => c.capability === 'texts').map((c) => c.id)).toEqual(TEXTS_CHECKS);
  });

  it('derives the sample download from the first search result when conformance.json names none', async () => {
    const { code, report } = await run({
      config: (c) => {
        c['texts'] = { query: { text: 'tales', language: 'en' }, pages: 2 };
        c['errors'] = [];
      },
    });
    expect(code).toBe(0);
    expect(text(byId(report, 'texts.fresh-descriptor'))).toContain('getTextDownload (epub of t1)');
    expect(text(byId(report, 'texts.format-request'))).toContain('not exercised');
    expect(text(byId(report, 'texts.rate-limit'))).toContain('no rate-limited scenario');
  });

  it('calls the entry points with the argument shapes the app gateway sends', async () => {
    const strict = editSource(
      'async function searchTexts(q, page) {',
      `async function searchTexts(q, page) {
  if (Object.keys(q).join() !== 'text,author,language' || q.language !== 'en') throw new Error('bad query ' + JSON.stringify(q));
  if (page !== null && typeof page !== 'string') throw new Error('bad page ' + String(page));
  if (arguments.length !== 2) throw new Error('searchTexts takes two arguments');`,
    ).replace(
      'async function getTextDownload(id, format) {',
      `async function getTextDownload(id, format) {
  if (arguments.length !== 2 || typeof id !== 'string' || (format !== 'epub' && format !== 'mobi' && format !== 'txt')) throw new Error('bad download args');`,
    );
    const { code, report } = await run({
      bundle: strict,
      config: (c) => {
        c['texts'] = { query: { text: 'tales', author: 'A. Keeper', language: 'EN' }, pages: 1 };
        c['errors'] = [];
      },
      files: fixtureFile([
        {
          request: { method: 'GET', url: 'https://catalogue.example.org/api/texts?q=tales&author=A.%20Keeper&language=en' },
          response: json(200, { items: [{ id: 't1', title: 'T', authors: ['A'], formats: [{ format: 'epub', size: 1 }] }] }),
        },
        download('t1', 'epub'),
      ]),
    });
    expect(code, JSON.stringify(report?.checks.filter((c) => c.status === 'fail'), null, 2)).toBe(0);
  });
});

describe('what the app drops, rejects or faults on, found in broken variants of the reference plugin', () => {
  const dropOne = editSource(
    '  if (res.body.next) result.nextPage',
    "  result.items.push({ id: 'bad' + String(page) + result.items.length, authors: [], formats: [{ format: 'epub' }] });\n  if (res.body.next) result.nextPage",
  );

  it('a malformed item among good ones is dropped alone: warnings, not a failure', async () => {
    const { code, report } = await run({ bundle: dropOne });
    expect(code).toBe(0);
    const dropped = byId(report, 'texts.dropped-items');
    expect(dropped.status).toBe('pass');
    expect(dropped.warnings.join('\n')).toContain('the app drops 1 of 3 item(s) and keeps the rest (item-dropped items[2]');
    expect(byId(report, 'texts.result-shape').warnings.join('\n')).toContain('the app drops or cuts data: item-dropped items[2]');
    expect(report?.summary.warnings).toBeGreaterThan(0);
  });

  it('a page whose every item is dropped fails', async () => {
    const bundle = editSource(
      '  if (res.body.next) result.nextPage',
      '  result.items = result.items.map(function (i) { return { id: i.id, authors: i.authors, formats: i.formats }; });\n  if (res.body.next) result.nextPage',
    );
    const { code, report } = await run({ bundle });
    expect(code).toBe(1);
    const dropped = byId(report, 'texts.dropped-items');
    expect(dropped.status).toBe('fail');
    expect(text(dropped)).toContain('the app drops every one of the 2 item(s)');
    expect(text(dropped)).toContain('the user sees no result for this page');
  });

  it('an unknown format is removed from its item with a warning', async () => {
    const bundle = editSource('return { format: f.format,', "return { format: f.format === 'txt' ? 'pdf' : f.format,");
    const { code, report } = await run({ bundle });
    expect(code).toBe(0);
    expect(text(byId(report, 'texts.dropped-items'))).toContain('removes 2 format entries (unknown format, repeated format or not an object) and keeps the text');
    expect(text(byId(report, 'texts.result-shape'))).toContain('field-dropped items[0].formats[1] unknown-value');
  });

  it('a format name in upper case is unknown: the items have no format left and are dropped', async () => {
    const bundle = editSource('return { format: f.format,', 'return { format: f.format.toUpperCase(),');
    const { code, report } = await run({ bundle });
    expect(code).toBe(1);
    expect(text(byId(report, 'texts.dropped-items'))).toContain('item-dropped items[0].formats empty');
  });

  it('a label over the limit and a repeated format are cut with warnings', async () => {
    const bundle = editSource("label: f.label };", "label: 'L'.repeat(150) };").replace(
      'formats: t.formats.map(',
      'formats: t.formats.concat(t.formats.slice(0, 1)).map(',
    );
    const { code, report } = await run({ bundle });
    expect(code).toBe(0);
    const shape = text(byId(report, 'texts.result-shape'));
    expect(shape).toContain('field-dropped items[0].formats[0].label too-long');
    expect(shape).toContain('formats[2] duplicate-id');
  });

  it('an item carrying a price is dropped (a text has no availability or price)', async () => {
    const bundle = editSource('        language: t.language,', "        language: t.language,\n        price: 3,");
    const { report } = await run({ bundle });
    expect(text(byId(report, 'texts.dropped-items'))).toContain('unsupported-availability');
    expect(byId(report, 'texts.dropped-items').status).toBe('fail');
  });

  it('more items than the app keeps are cut with a warning', async () => {
    const bundle = editSource(
      '  if (res.body.next) result.nextPage',
      "  while (result.items.length < 101) result.items.push({ id: 'x' + String(page) + result.items.length, title: 'T', authors: [], formats: [{ format: 'txt' }] });\n  if (res.body.next) result.nextPage",
    );
    const { code, report } = await run({ bundle });
    expect(code).toBe(0);
    expect(text(byId(report, 'texts.result-shape'))).toContain('truncated items too-many');
  });

  it('a content key on a text descriptor is rejected as invalid-descriptor', async () => {
    const bundle = editSource('    format: format,\n', '    format: format,\n    contentKey: {},\n');
    const { code, report } = await run({ bundle });
    expect(code).toBe(1);
    const shape = byId(report, 'texts.result-shape');
    expect(shape.status).toBe('fail');
    expect(text(shape)).toContain('the app rejects the result (invalid-descriptor contentKey content-key-not-allowed): plugin-fault reason invalid-descriptor');
  });

  it('a size over 100 MiB is rejected', async () => {
    const { report } = await run({ bundle: editSource('sizeBytes: res.body.size }', 'sizeBytes: 104857601 }') });
    expect(text(byId(report, 'texts.result-shape'))).toContain('invalid-descriptor file.sizeBytes out-of-range');
  });

  it('a download URL off the plugin allowlist is rejected', async () => {
    const { code, report } = await run({ bundle: editSource('url: res.body.url', "url: 'https://evil.example.net/t.epub'") });
    expect(code).toBe(1);
    expect(text(byId(report, 'texts.result-shape'))).toContain('invalid-descriptor file.url url-not-allowed');
  });

  it('a plain HTTP download URL is rejected', async () => {
    const { code, report } = await run({ bundle: editSource('url: res.body.url', "url: 'http://files.example.org/t.epub'") });
    expect(code).toBe(1);
    expect(text(byId(report, 'texts.result-shape'))).toContain('invalid-descriptor file.url invalid-url');
  });

  it('a descriptor for another format than requested is rejected', async () => {
    const { report } = await run({ bundle: editSource('    format: format,\n', "    format: 'txt',\n") });
    expect(text(byId(report, 'texts.result-shape'))).toContain('invalid-descriptor format format-mismatch');
  });

  it('a requested format the plugin ignores fails texts.format-request (and the format-mismatch of a real download)', async () => {
    const bundle = editSource("query({ format: format })", "query({ format: 'epub' })").replace('    format: format,\n', "    format: 'epub',\n");
    const { code, report } = await run({ bundle, files: fixtureFile([download('t2', 'epub'), download('t3', 'epub', 404)]) });
    expect(code).toBe(1);
    const request = byId(report, 'texts.format-request');
    expect(request.status).toBe('fail');
    expect(text(request)).toContain('getTextDownload (mobi of t1, a format it does not offer) returned a descriptor the app rejects (invalid-descriptor format format-mismatch)');
    expect(text(request)).toContain("throw host.PluginError('not-entitled', message, { reason: 'not-found' })");
    expect(text(byId(report, 'texts.result-shape'))).toContain('getTextDownload (mobi of t2): the app rejects the result (invalid-descriptor format format-mismatch)');
  });

  it('serving a format the text does not offer is a warning', async () => {
    const bundle = editSource("query({ format: format })", "query({ format: 'epub' })");
    const { code, report } = await run({ bundle, files: fixtureFile([download('t2', 'epub'), download('t3', 'epub', 404)]) });
    expect(code).toBe(0);
    expect(byId(report, 'texts.format-request').warnings.join('\n')).toContain('returned a mobi descriptor although the text does not offer it');
  });

  it('not-entitled without reason not-found for a missing format is a warning', async () => {
    const bundle = editSource(", { reason: 'not-found' }", '');
    const { report } = await run({
      bundle,
      config: (c) => {
        c['errors'] = [];
      },
    });
    expect(byId(report, 'texts.format-request').warnings.join('\n')).toContain('reported not-entitled without reason "not-found"');
  });
});

describe('rate-limit mapping and the error taxonomy', () => {
  it('a plain Error thrown on a 429 is a plugin fault, not a rate-limited error', async () => {
    const { code, report } = await run({ bundle: editSource(RATE_LIMIT_LINE, "throw new Error('slow down');") });
    expect(code).toBe(1);
    const taxonomy = byId(report, 'texts.error-taxonomy');
    expect(taxonomy.status).toBe('fail');
    expect(text(taxonomy)).toContain('searchTexts (expected rate-limited failure) threw "Error: slow down", which is not a host.PluginError');
    expect(text(taxonomy)).toContain('plugin-fault reason exception');
    expect(byId(report, 'texts.rate-limit').status).toBe('skip');
  });

  it('another code on a 429 does not match the scenario', async () => {
    const { code, report } = await run({ bundle: editSource(RATE_LIMIT_LINE, "throw host.PluginError('network', 'busy');") });
    expect(code).toBe(1);
    expect(text(byId(report, 'texts.error-taxonomy'))).toContain('reported a network error, but the scenario expects rate-limited');
  });

  it('a retryAfterSeconds over the cap is capped by the app and warned about', async () => {
    const bundle = editSource('retryAfterSeconds: wait > 0 ? wait : undefined', 'retryAfterSeconds: 999999');
    const cap = getLimits().logs.maxPluginRetryAfterSeconds;
    const { code, report } = await run({
      bundle,
      config: (c) => {
        firstExpect(c)['retryAfterSeconds'] = cap;
      },
    });
    expect(code).toBe(0);
    expect(byId(report, 'texts.error-taxonomy').warnings.join('\n')).toContain(`retryAfterSeconds 999999 is over the cap: the app waits ${cap} s at most`);
    expect(text(byId(report, 'texts.rate-limit'))).toContain(`the app stops calling searchTexts for ${cap} s`);
  });

  it('a scenario that expects the uncapped value fails', async () => {
    const bundle = editSource('retryAfterSeconds: wait > 0 ? wait : undefined', 'retryAfterSeconds: 999999');
    const { code, report } = await run({ bundle });
    expect(code).toBe(1);
    expect(text(byId(report, 'texts.error-taxonomy'))).toContain(`asked for a retry after ${getLimits().logs.maxPluginRetryAfterSeconds} s, but the scenario expects 7 s`);
  });

  it('a negative retryAfterSeconds is dropped by the app (default back-off)', async () => {
    const bundle = editSource('retryAfterSeconds: wait > 0 ? wait : undefined', 'retryAfterSeconds: -5');
    const { report } = await run({
      bundle,
      config: (c) => {
        delete firstExpect(c)['retryAfterSeconds'];
      },
    });
    expect(byId(report, 'texts.error-taxonomy').warnings.join('\n')).toContain('retryAfterSeconds -5 is negative or not a finite number');
    expect(byId(report, 'texts.rate-limit').warnings.join('\n')).toContain('is negative or not finite: the app drops it and waits its default 60 s');
  });

  it('a rate-limited error without retryAfterSeconds is a warning: the app waits 60 s', async () => {
    const bundle = editSource('{ retryAfterSeconds: wait > 0 ? wait : undefined }', '{}');
    const { code, report } = await run({
      bundle,
      config: (c) => {
        delete firstExpect(c)['retryAfterSeconds'];
      },
    });
    expect(code).toBe(0);
    expect(byId(report, 'texts.rate-limit').warnings.join('\n')).toContain('rate-limited without retryAfterSeconds: the app then waits its default 60 s');
  });

  it('a thrown string is not a host.PluginError', async () => {
    const { report } = await run({ bundle: editSource(RATE_LIMIT_LINE, "throw 'rate limited';") });
    expect(text(byId(report, 'texts.error-taxonomy'))).toContain('threw "rate limited", which is not a host.PluginError');
  });
});

describe('entry points, ids, paging, limits', () => {
  it('a missing getTextDownload fails texts.entry-points', async () => {
    const { code, report } = await run({ bundle: editSource('async function getTextDownload(', 'async function getTextDownloadX(') });
    expect(code).toBe(1);
    const entry = byId(report, 'texts.entry-points');
    expect(entry.status).toBe('fail');
    expect(text(entry)).toContain('getTextDownload is not exported: the manifest declares "texts", which requires searchTexts, getTextDownload');
  });

  it('a missing searchTexts fails texts.entry-points and the rest is skipped or reported once', async () => {
    const { code, report } = await run({ bundle: editSource('async function searchTexts(', 'async function searchTextsX(') });
    expect(code).toBe(1);
    expect(text(byId(report, 'texts.entry-points'))).toContain('searchTexts is not exported');
  });

  it('ids that change between identical calls fail texts.stable-ids', async () => {
    const bundle = `let calls = 0;\n${editSource('        id: t.id,', '        id: t.id + String(calls++),')}`;
    const { code, report } = await run({ bundle });
    expect(code).toBe(1);
    const stable = byId(report, 'texts.stable-ids');
    expect(stable.status).toBe('fail');
    expect(text(stable)).toContain('two identical searchTexts calls returned different ids');
  });

  it('ignoring the page token fails texts.paging', async () => {
    const { code, report } = await run({ bundle: editSource('language: q.language, page: page }', 'language: q.language }') });
    expect(code).toBe(1);
    const paging = byId(report, 'texts.paging');
    expect(paging.status).toBe('fail');
    expect(text(paging)).toContain('page 2 returned the page token "p2" that page 1 returned already');
    expect(text(paging)).toContain('the plugin ignores the page token it is given');
  });

  it('an expired descriptor is a warning (the app refreshes it before a transfer)', async () => {
    const { code, report } = await run({ bundle: editSource('expiresAt: res.body.expiresAt', "expiresAt: '2026-01-01T00:00:10Z'") });
    expect(code).toBe(0);
    expect(byId(report, 'texts.fresh-descriptor').warnings.join('\n')).toContain('is within 60 s of now (the mock clock) or past');
  });

  it('a plugin that spins in searchTexts breaks texts.limits', async () => {
    const bundle = editSource('async function searchTexts(q, page) {', 'async function searchTexts(q, page) {\n  for (;;) {}');
    const { code, report } = await run({ bundle });
    expect(code).toBe(1);
    expect(byId(report, 'texts.limits').status).toBe('fail');
    expect(text(byId(report, 'texts.limits'))).toContain('searchTexts');
  }, 60_000);

  it('a request no fixture answers fails bundle.fixtures (the suite never reaches the network)', async () => {
    const { code, report } = await run({ bundle: editSource("'/texts' +", "'/catalogue' +") });
    expect(code).toBe(1);
    expect(text(byId(report, 'bundle.fixtures'))).toContain('no fixture answers GET https://catalogue.example.org/api/catalogue?');
  });
});

describe('capabilities: only the declared ones are checked', () => {
  const searchPart = [
    "async function search(q, page) { return { items: [{ id: 'b1', title: 'A Book', authors: ['An Author'], availability: 'free' }] }; }",
    "async function getDetails(id) { return { id: id, title: 'A Book', authors: ['An Author'], availability: 'free' }; }",
  ].join('\n');

  it('a plugin with search and texts gets both sets of checks', async () => {
    const { code, report } = await run({
      bundle: `${textsReferenceSource()}\n${searchPart}`,
      manifest: (m) => {
        m['capabilities'] = ['search', 'texts'];
      },
    });
    expect(code).toBe(0);
    const ids = (report as ConformanceReport).checks.map((c) => c.id);
    expect(ids.filter((i) => i.startsWith('search.'))).toEqual(['search.entry-points', 'search.result-shape', 'search.error-taxonomy', 'search.limits', 'search.stable-ids', 'search.paging']);
    expect(ids.filter((i) => i.startsWith('texts.'))).toEqual(TEXTS_CHECKS);
    expect((report as ConformanceReport).capabilities).toEqual(['search', 'texts']);
  });

  it('a search-only plugin gets no texts checks even when its bundle exports searchTexts', async () => {
    const { report } = await run({
      bundle: `${textsReferenceSource()}\n${searchPart}`,
      manifest: (m) => {
        m['capabilities'] = ['search'];
      },
    });
    expect((report as ConformanceReport).checks.filter((c) => c.id.startsWith('texts.'))).toEqual([]);
    expect((report as ConformanceReport).checks.some((c) => c.id.startsWith('search.'))).toBe(true);
  });

  it('an error scenario for a search entry is ignored by a texts-only plugin', async () => {
    const { code, report } = await run({
      config: (c) => {
        (c['errors'] as unknown[]).push({ entry: 'search', args: [{ text: 'x' }, null], expect: { code: 'network' } });
      },
    });
    expect(code).toBe(0);
    expect(byId(report, 'texts.error-taxonomy').status).toBe('pass');
  });
});

describe('conformance.json inputs for texts', () => {
  it('has defaults: query "test", three pages, no download or not-offered probe', () => {
    const config = parseConformanceConfig(undefined);
    expect(config.texts).toEqual({ query: { text: 'test' }, pages: 3, downloads: [] });
  });

  it('reads the query, downloads and the not-offered probe; the language is canonical', () => {
    const config = parseConformanceConfig(
      JSON.stringify({
        texts: { query: { text: 'x', author: 'a', language: 'PT-br' }, pages: 2, downloads: [{ id: 't', format: 'txt' }], notOffered: { id: 't', format: 'mobi' } },
      }),
    );
    expect(config.texts).toEqual({
      query: { text: 'x', author: 'a', language: 'pt-BR' },
      pages: 2,
      downloads: [{ id: 't', format: 'txt' }],
      notOffered: { id: 't', format: 'mobi' },
    });
  });

  it.each([
    ['a format the host does not know', { downloads: [{ id: 't', format: 'pdf' }] }, /texts\.downloads\[0\]\.format: expected one of epub, mobi, txt/],
    ['a format in upper case', { notOffered: { id: 't', format: 'EPUB' } }, /texts\.notOffered\.format: expected one of/],
    ['a language the app refuses', { query: { text: 'x', language: 'english please' } }, /texts\.query\.language: "english please" is not a BCP 47 language tag/],
    ['an unknown member', { downloads: [], extra: 1 }, /texts\.extra: unknown member/],
  ])('refuses %s', (_name, texts, message) => {
    expect(() => parseConformanceConfig(JSON.stringify({ texts }))).toThrow(ConformanceConfigError);
    expect(() => parseConformanceConfig(JSON.stringify({ texts }))).toThrow(message);
  });

  it('a bad conformance.json is an unusable run (exit 2), not a failed check', async () => {
    const result = await conformance(
      writeTextsProject({
        config: (c) => {
          c['texts'] = { downloads: [{ id: 't1', format: 'pdf' }] };
        },
      }),
      '--json',
    );
    expect(result.code).toBe(2);
    expect(result.err).toContain('conformance.json: texts.downloads[0].format');
  });
});

describe('the mock host for a texts-only plugin', () => {
  const manifest = () => {
    const dir = writeTextsProject();
    const checked = checkManifestFile(dir, process.cwd());
    if (checked.manifest === undefined) throw new Error('invalid reference manifest');
    return { dir, manifest: checked.manifest };
  };

  it('loads a bundle with only the texts entry points and answers them from fixtures', async () => {
    const { dir, manifest: m } = manifest();
    const host = new MockHost({ manifest: m, fixtures: loadFixtureDir(join(dir, 'fixtures')) });
    expect(host.members).toContain('fetch');
    expect(host.members.some((x) => x.startsWith('auth.'))).toBe(false);
    const engine = await host.load(textsReferenceSource(), { entryPoints: ['searchTexts', 'getTextDownload'] });
    try {
      const page = await engine.call('searchTexts', [{ text: 'tales', language: 'en' }, null]);
      const verdict = validateTextSearchResult(page, { allowlist: DomainAllowlist.parse(m.permissions.network), now: host.clock.now() });
      expect(verdict.ok && verdict.value.items.map((i) => i.id)).toEqual(['t1', 't2']);
      const descriptor = await engine.call('getTextDownload', ['t1', 'epub']);
      const checked = validateTextDownloadDescriptor(descriptor, { allowlist: DomainAllowlist.parse(m.permissions.network), now: host.clock.now() }, 'epub');
      expect(checked.ok && checked.value.file.url.toString()).toBe('https://files.example.org/texts/t1.epub');
      expect(host.calls.filter((c) => c.member === 'fetch')).toHaveLength(2);
    } finally {
      await engine.dispose();
    }
  });

  it('refuses to load a texts bundle that lacks a required entry point, naming it', async () => {
    const { dir, manifest: m } = manifest();
    const host = new MockHost({ manifest: m, fixtures: loadFixtureDir(join(dir, 'fixtures')) });
    const bundle = editSource('async function getTextDownload(', 'async function other(');
    await expect(host.load(bundle, { entryPoints: ['searchTexts', 'getTextDownload'] })).rejects.toSatisfy(
      (e: unknown) => e instanceof PluginFault && e.reason === 'missing-entry-point' && e.entryPoint === 'getTextDownload',
    );
  });

  it('runs the texts entry points under the default call deadline, as the app does (no override)', () => {
    const { watchdog } = getLimits();
    expect(watchdog.pluginCallDeadlinesMs['searchTexts']).toBeUndefined();
    expect(watchdog.pluginCallDeadlinesMs['getTextDownload']).toBeUndefined();
    expect(watchdog.pluginCallDeadlineMs).toBe(30_000);
  });

  it('keeps the plugin inside its manifest: a host on no allowlist is refused by host.fetch', async () => {
    const { dir, manifest: m } = manifest();
    const host = new MockHost({ manifest: m, fixtures: loadFixtureDir(join(dir, 'fixtures')) });
    const bundle = editSource("API = 'https://catalogue.example.org/api'", "API = 'https://elsewhere.example.net/api'");
    const engine = await host.load(bundle, { entryPoints: ['searchTexts', 'getTextDownload'] });
    try {
      await expect(engine.call('searchTexts', [{ text: 'tales' }, null])).rejects.toBeInstanceOf(PluginFault);
    } finally {
      await engine.dispose();
    }
  });
});

describe('the shared vectors of the texts contracts', () => {
  const vectors = casesOf(loadVectors('contracts.json'), 'cases');
  const texts = vectors.filter((c) => c['contract'] === 'texts' || c['contract'] === 'text-download');

  it('hold a case for every rule of the texts suite, produced by the app validators', () => {
    const names = new Set(texts.map((c) => c.name));
    for (const rule of [
      'texts/valid',
      'texts/missing-title',
      'texts/format-unknown-dropped',
      'texts/format-upper-case',
      'texts/format-duplicate',
      'texts/formats-over-sixteen',
      'texts/over-hundred',
      'texts/availability-refused',
      'texts/malformed-item-among-good',
      'text-download/content-key',
      'text-download/content-key-empty-object',
      'text-download/content-key-false',
      'text-download/content-key-null',
      'text-download/format-mismatch',
      'text-download/format-unknown',
      'text-download/size-over',
      'text-download/size-max',
      'text-download/url-off-allowlist',
      'text-download/url-plain-http',
      'text-download/files-two',
    ]) {
      expect(names.has(rule), rule).toBe(true);
    }
    expect(texts.length).toBeGreaterThanOrEqual(50);
  });

  it('are all consumed here: the SDK validators agree with the app on each', () => {
    const header = loadVectors('contracts.json').header['context'] as { now: string; allowlist: string[] };
    const context = { allowlist: DomainAllowlist.parse(header.allowlist), now: Date.parse(header.now) };
    const expand = (v: unknown): unknown => {
      if (Array.isArray(v)) return v.map(expand);
      if (typeof v === 'object' && v !== null) {
        const entries = Object.entries(v);
        if (entries.length === 1 && entries[0]?.[0] === '$repeat') {
          const [t, n] = entries[0][1] as [string, number];
          return t.repeat(n);
        }
        return Object.fromEntries(entries.map(([k, x]) => [k, expand(x)]));
      }
      return v;
    };
    let consumed = 0;
    for (const c of texts) {
      const input = expand(c['input']);
      const options = (c['options'] ?? {}) as Record<string, unknown>;
      const result =
        c['contract'] === 'texts'
          ? validateTextSearchResult(input, context)
          : validateTextDownloadDescriptor(input, context, options['requested'] as 'epub' | 'mobi' | 'txt' | undefined);
      const expected = c['expected'] as { ok: boolean; reason?: string };
      expect(result.ok, c.name).toBe(expected.ok);
      if (!result.ok) expect(result.rejection.reason, c.name).toBe(expected.reason);
      consumed++;
    }
    expect(consumed).toBe(texts.length);
  });
});

describe('the reference plugin project', () => {
  it('is plain JavaScript with no search or source entry point', () => {
    const source = readFileSync(join(TEXTS_REFERENCE_DIR, 'plugin.js'), 'utf8');
    expect(source).toMatch(/async function searchTexts\(/);
    expect(source).toMatch(/async function getTextDownload\(/);
    expect(source).not.toMatch(/function (search|getDetails|getDownload)\(/);
  });
});
