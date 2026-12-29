import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';
import { run, runAsync } from '../src/cli.js';
import { type CheckResult, type ConformanceReport, parseConformanceConfig, ConformanceConfigError } from '../src/conformance/index.js';
import { HOST_ROOTS, referencedHostMembers } from '../src/conformance/suite.js';
import { hostMemberNames } from '../src/docs/gen-host.js';
import { layoutFor } from '../src/docs/paths.js';
import { fixturePluginSource, type ProjectOptions, writeProject } from './support/conformance-project.js';

interface Outcome {
  readonly code: number;
  readonly out: string;
  readonly err: string;
  readonly report: ConformanceReport | undefined;
}

/** `golpo-plugin test --conformance --json <dir>` through the real CLI entry. */
async function conformance(dir: string, ...extra: string[]): Promise<Outcome> {
  let out = '';
  let err = '';
  const code = await runAsync(['test', '--conformance', '--no-build', dir, ...extra], { out: (t) => (out += t), err: (t) => (err += t) });
  const report = extra.includes('--json') && out.startsWith('{') ? (JSON.parse(out) as ConformanceReport) : undefined;
  return { code, out, err, report };
}

const byId = (report: ConformanceReport | undefined, id: string): CheckResult => {
  const check = report?.checks.find((c) => c.id === id);
  if (check === undefined) throw new Error(`no check ${id} in ${report?.checks.map((c) => c.id).join(', ') ?? 'no report'}`);
  return check;
};

const text = (c: CheckResult): string => [...c.details, ...c.warnings].join('\n');

/** A minimal well-behaved search plugin, with `search` and `getDetails` bodies a variant may replace. */
function searchPlugin(options: { search?: string; getDetails?: string; extra?: string } = {}): string {
  return [
    options.extra ?? '',
    options.search ?? `async function search(q, page) { return { items: [{ id: 'b1', title: 'A Book', authors: ['An Author'], availability: 'free' }] }; }`,
    options.getDetails ?? `async function getDetails(id) { return { id: id, title: 'A Book', authors: ['An Author'], availability: 'free' }; }`,
  ].join('\n');
}

const noSignIn = { 'conformance.json': JSON.stringify({ format: 1, account: { signIn: false } }) };

const asCapabilities = (...capabilities: string[]) => (m: Record<string, unknown>) => {
  m['capabilities'] = capabilities;
  // Sign-in domains need the account capability.
  if (!capabilities.includes('account')) delete (m['permissions'] as Record<string, unknown>)['signIn'];
};

async function variant(bundle: string, capabilities: string[], extra: Parameters<typeof writeProject>[0] = {}): Promise<Outcome> {
  const dir = writeProject({ inputs: false, ...extra, bundle, manifest: asCapabilities(...capabilities) });
  return conformance(dir, '--json');
}

describe("the runtime's well-behaved fixture plugin", () => {
  it('passes every check of every capability, through the CLI, with the recorded fixtures', async () => {
    const result = await conformance(writeProject(), '--json');
    expect(result.err).toBe('');
    expect(result.code).toBe(0);
    const report = result.report as ConformanceReport;
    expect(report.ok).toBe(true);
    expect(report.plugin).toEqual({ id: 'test.conformance.store', version: '1.0.0' });
    expect(report.capabilities).toEqual(['search', 'source', 'account', 'metadata', 'progress-sync', 'texts']);
    const failing = report.checks.filter((c) => c.status !== 'pass');
    expect(failing, JSON.stringify(failing, null, 2)).toEqual([]);
    expect(report.summary).toMatchObject({ failed: 0, skipped: 0 });
    // The checks of each capability, by stable id.
    expect(report.checks.map((c) => c.id)).toEqual([
      'bundle.load',
      'search.entry-points',
      'search.result-shape',
      'search.error-taxonomy',
      'search.limits',
      'search.stable-ids',
      'search.paging',
      'source.entry-points',
      'source.result-shape',
      'source.error-taxonomy',
      'source.limits',
      'source.fresh-descriptor',
      'account.entry-points',
      'account.result-shape',
      'account.error-taxonomy',
      'account.limits',
      'account.sign-in',
      'account.sign-out',
      'account.acquire-idempotency',
      'account.acquire-requires-token',
      'metadata.entry-points',
      'metadata.result-shape',
      'metadata.error-taxonomy',
      'metadata.limits',
      'progress-sync.entry-points',
      'progress-sync.result-shape',
      'progress-sync.error-taxonomy',
      'progress-sync.limits',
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
      'bundle.fixtures',
      'bundle.host-members',
    ]);
    // The scenarios of conformance.json ran as expected errors.
    expect(text(byId(report, 'search.error-taxonomy'))).toContain('reported rate-limited as the scenario expects');
    expect(text(byId(report, 'search.paging'))).toContain('followed 3 pages');
    expect(text(byId(report, 'account.acquire-idempotency'))).toContain('identical on a repeat');
  });

  it('prints a readable report and exits 0', async () => {
    const result = await conformance(writeProject());
    expect(result.code).toBe(0);
    expect(result.out).toMatch(/^Conformance of test\.conformance\.store 1\.0\.0: search, source, account, metadata, progress-sync, texts\n/);
    expect(result.out).toContain('PASS  search.error-taxonomy');
    expect(result.out).toMatch(/Conformant: 40 passed, 0 failed, 0 skipped, 0 warnings\n$/);
  });

  it('fails a changed plugin whose requests no fixture answers (drift from the recorded store)', async () => {
    const edited = fixturePluginSource().replace("'/search' +", "'/find' +");
    const result = await conformance(writeProject({ bundle: edited }), '--json');
    expect(result.code).toBe(1);
    const fixtures = byId(result.report, 'bundle.fixtures');
    expect(fixtures.status).toBe('fail');
    expect(text(fixtures)).toContain('no fixture answers GET https://api.example.org/v1/find?');
  });
});

describe('a plugin that throws a string fails the error taxonomy', () => {
  it('names the rule and what to use instead', async () => {
    const { code, report } = await variant(searchPlugin({ search: "async function search(q, page) { throw 'boom'; }" }), ['search']);
    expect(code).toBe(1);
    const check = byId(report, 'search.error-taxonomy');
    expect(check.status).toBe('fail');
    expect(text(check)).toContain('search (first page) threw "boom", which is not a host.PluginError');
    expect(text(check)).toContain('plugin-fault reason exception');
    expect(text(check)).toContain('throw host.PluginError(code, message)');
    expect(report?.ok).toBe(false);
  });

  it('a plain Error is the same fault', async () => {
    const { report } = await variant(searchPlugin({ getDetails: "async function getDetails(id) { throw new Error('nope'); }" }), ['search']);
    const check = byId(report, 'search.error-taxonomy');
    expect(check.status).toBe('fail');
    expect(text(check)).toContain('getDetails (details of b1) threw "Error: nope", which is not a host.PluginError');
  });

  it('an unknown error code and the plugin-fault code are faults too', async () => {
    const unknown = await variant(searchPlugin({ search: "async function search() { throw host.PluginError('teapot', 'short and stout'); }" }), ['search']);
    expect(text(byId(unknown.report, 'search.error-taxonomy'))).toContain('unknown code "teapot"');
    const fault = await variant(searchPlugin({ search: "async function search() { throw host.PluginError('plugin-fault', 'mine'); }" }), ['search']);
    expect(text(byId(fault.report, 'search.error-taxonomy'))).toContain('code "plugin-fault": that code is the host\'s own');
  });

  it('keeps good item tags and warns with the reason of each dropped one; below API 1.4 the whole list goes', async () => {
    const search = `async function search(q, page) { return { items: [{ id: 'b1', title: 'A Book', authors: ['An Author'], availability: 'free', tags: ['M4B', 'Owned', '$5', 'm4b', 'A tag that is too long'] }] }; }`;
    const run = async (apiVersion: string): Promise<CheckResult> => {
      const dir = writeProject({
        inputs: false,
        bundle: searchPlugin({ search }),
        manifest: (m) => {
          asCapabilities('search')(m);
          m['apiVersion'] = apiVersion;
        },
      });
      return byId((await conformance(dir, '--json')).report, 'search.result-shape');
    };
    const now = await run('1.4');
    expect(now.status).toBe('pass');
    const warnings = now.warnings.join('\n');
    for (const [i, reason] of ['reserved-tag', 'price-tag', 'duplicate-tag', 'too-long'].entries()) {
      expect(warnings).toContain(`field-dropped items[0].tags[${i + 1}] ${reason}`);
    }
    expect(warnings).not.toContain('tags[0]');
    const before = await run('1.3');
    expect(before.status).toBe('pass');
    expect(before.warnings.join('\n')).toContain('field-dropped items[0].tags needs-newer-api');
  });

  it('a PluginError with an allowed code is not a fault; the result cannot be judged, and a dropped reason warns', async () => {
    const { report } = await variant(
      searchPlugin({ search: "async function search() { throw host.PluginError('rate-limited', 'slow', { reason: 'busy', retryAfterSeconds: 5 }); }" }),
      ['search'],
    );
    const taxonomy = byId(report, 'search.error-taxonomy');
    expect(taxonomy.status).toBe('pass');
    expect(taxonomy.warnings.join('\n')).toContain('reason "busy" on a rate-limited error is dropped by the app');
    const shape = byId(report, 'search.result-shape');
    expect(shape.status).toBe('fail');
    expect(text(shape)).toContain('ended with a rate-limited error');
  });
});

describe('entry points', () => {
  it('a declared capability whose entry point is missing fails entry-points, naming it', async () => {
    const { code, report } = await variant("async function search() { return { items: [] }; }", ['search']);
    expect(code).toBe(1);
    const check = byId(report, 'search.entry-points');
    expect(check.status).toBe('fail');
    expect(text(check)).toContain('getDetails is not exported');
    // Everything else still runs.
    expect(byId(report, 'search.result-shape').status).toBe('pass');
  });

  it('only the declared capabilities are checked', async () => {
    const { code, report } = await variant('async function lookupMetadata(q) { return []; }', ['metadata']);
    expect(code).toBe(0);
    expect((report as ConformanceReport).capabilities).toEqual(['metadata']);
    const ids = (report as ConformanceReport).checks.map((c) => c.id);
    expect(ids.filter((id) => /^(search|source|account|texts|progress-sync)\./.test(id))).toEqual([]);
    expect(ids).toEqual(expect.arrayContaining(['metadata.entry-points', 'metadata.result-shape', 'metadata.error-taxonomy', 'metadata.limits']));
  });

  it('a bundle that throws while loading fails bundle.load and skips the capability checks', async () => {
    const { code, report } = await variant("throw new Error('at load');", ['metadata']);
    expect(code).toBe(1);
    expect(byId(report, 'bundle.load').status).toBe('fail');
    expect(text(byId(report, 'bundle.load'))).toContain('plugin-fault reason exception');
    expect(byId(report, 'metadata.entry-points').status).toBe('skip');
  });
});

describe('result shapes (representative cases of each contract; the shared vectors cover the rest)', () => {
  const cases: readonly { readonly name: string; readonly capability: string; readonly bundle: string; readonly check: string; readonly message: RegExp }[] = [
    {
      name: 'search: not an object',
      capability: 'search',
      bundle: searchPlugin({ search: 'async function search() { return 5; }' }),
      check: 'search.result-shape',
      message: /search \(first page\): the app rejects the result \(invalid-output not-an-object\)/,
    },
    {
      name: 'search: items missing',
      capability: 'search',
      bundle: searchPlugin({ search: 'async function search() { return { results: [] }; }' }),
      check: 'search.result-shape',
      message: /invalid-output items missing-field/,
    },
    {
      name: 'details: another id than requested',
      capability: 'search',
      bundle: searchPlugin({ getDetails: "async function getDetails(id) { return { id: 'other', title: 'T', authors: [], availability: 'free' }; }" }),
      check: 'search.result-shape',
      message: /getDetails \(details of b1\): the app rejects the result \(invalid-output id id-mismatch\)/,
    },
    {
      name: 'source: no files',
      capability: 'source',
      bundle: 'async function getDownload(id) { return { files: [] }; }',
      check: 'source.result-shape',
      message: /getDownload \(download of conformance-book\): the app rejects the result \(invalid-descriptor files empty\): plugin-fault reason invalid-descriptor/,
    },
    {
      name: 'source: a cipher the host does not implement',
      capability: 'source',
      bundle:
        "async function getDownload(id) { return { files: [{ url: 'https://api.example.org/a.mp3', sizeBytes: 5, mimeType: 'audio/mpeg' }], contentKey: { scheme: 'rot13', key: 'AAAA' } }; }",
      check: 'source.result-shape',
      message: /unsupported-cipher contentKey\.scheme unknown-value/,
    },
    {
      name: 'account: signedIn is not a boolean',
      capability: 'account',
      bundle: accountPlugin("async function getAccount() { return { signedIn: 'yes' }; }"),
      check: 'account.result-shape',
      message: /getAccount \(before sign-in\): the app rejects the result \(invalid-output signedIn wrong-type\)/,
    },
    {
      name: 'account: acquire answers an unknown status',
      capability: 'account',
      bundle: accountPlugin("async function acquire() { return { status: 'maybe' }; }"),
      check: 'account.result-shape',
      message: /acquire \(first confirmation\): the app rejects the result \(invalid-output status unknown-value\)/,
    },
    {
      name: 'metadata: an object instead of a list',
      capability: 'metadata',
      bundle: 'async function lookupMetadata() { return { candidates: [] }; }',
      check: 'metadata.result-shape',
      message: /invalid-output not-a-list/,
    },
    {
      name: 'progress: more accepted than pushed',
      capability: 'progress-sync',
      bundle: 'async function pushProgress(e) { return { accepted: 99 }; }\nasync function pullProgress() { return []; }',
      check: 'progress-sync.result-shape',
      message: /pushProgress \(push\): the app rejects the result \(invalid-output accepted out-of-range\)/,
    },
    {
      name: 'texts: a content key on a text descriptor',
      capability: 'texts',
      bundle: [
        "async function searchTexts() { return { items: [{ id: 't1', title: 'T', authors: [], formats: [{ format: 'epub' }] }] }; }",
        "async function getTextDownload() { return { file: { url: 'https://api.example.org/t.epub' }, format: 'epub', contentKey: { scheme: 'aes-128-ctr' } }; }",
      ].join('\n'),
      check: 'texts.result-shape',
      message: /invalid-descriptor contentKey content-key-not-allowed/,
    },
  ];

  function accountPlugin(override: string): string {
    const defaults: Record<string, string> = {
      getAccount: 'async function getAccount() { return { signedIn: false }; }',
      signIn: 'async function signIn() {}',
      signOut: 'async function signOut() {}',
      acquire: "async function acquire() { return { status: 'owned' }; }",
    };
    const name = /function (\w+)/.exec(override)?.[1] as string;
    return Object.values({ ...defaults, [name]: override }).join('\n');
  }

  it.each(cases)('$name', async ({ capability, bundle, check, message }) => {
    const { code, report } = await variant(bundle, [capability]);
    expect(code).toBe(1);
    const result = byId(report, check);
    expect(result.status).toBe('fail');
    expect(text(result)).toMatch(message);
  });

  it('data the app drops is a warning, not a failure', async () => {
    const bundle = searchPlugin({
      search:
        "async function search() { return { items: [{ id: 'a', title: 'A', authors: ['x'], availability: 'free', durationSeconds: -5 }, { id: 'b', authors: [], availability: 'free' }], nextPage: ' bad ' }; }",
    });
    const { code, report } = await variant(bundle, ['search']);
    expect(code).toBe(0);
    const shape = byId(report, 'search.result-shape');
    expect(shape.status).toBe('pass');
    expect(shape.warnings).toEqual(
      expect.arrayContaining([
        expect.stringContaining('field-dropped nextPage invalid-id'),
        expect.stringContaining('field-dropped items[0].durationSeconds out-of-range'),
        expect.stringContaining('item-dropped items[1].title missing-field'),
      ]),
    );
  });
});

describe('limits and behaviour', () => {
  it('an oversize result is the output-limit fault', async () => {
    const bundle = searchPlugin({ search: "async function search() { return { items: [{ id: 'a', title: 'x'.repeat(3 * 1024 * 1024), authors: [], availability: 'free' }] }; }" });
    const { code, report } = await variant(bundle, ['search']);
    expect(code).toBe(1);
    const limits = byId(report, 'search.limits');
    expect(limits.status).toBe('fail');
    expect(text(limits)).toContain('returned a value over the bridge limits');
    expect(text(limits)).toContain('plugin-fault reason output-limit');
  });

  it('a runaway loop is the cpu-limit fault', { timeout: 60_000 }, async () => {
    const { code, report } = await variant(searchPlugin({ search: 'async function search() { for (;;) {} }' }), ['search']);
    expect(code).toBe(1);
    const limits = byId(report, 'search.limits');
    expect(limits.status).toBe('fail');
    expect(text(limits)).toContain('used more than its CPU budget (2000 ms)');
  });

  it('a result the sandbox cannot pass on (a getter) is reported as invalid-output', async () => {
    const bundle = searchPlugin({ search: "async function search() { return { items: [{ get id() { return 'a'; } }] }; }" });
    const { report } = await variant(bundle, ['search']);
    const shape = byId(report, 'search.result-shape');
    expect(shape.status).toBe('fail');
    expect(text(shape)).toContain('plugin-fault reason invalid-output');
  });

  it('a plugin that uses a host member its manifest does not grant fails bundle.host-members', async () => {
    const bundle = searchPlugin({ search: "async function search(q) { const r = await host.fetch('https://api.example.org/x'); return { items: [] }; }" });
    // The fixture manifest grants a network: remove it for this variant.
    const dir = writeProject({
      bundle,
      manifest: (m) => {
        m['capabilities'] = ['search'];
        m['permissions'] = { network: [], secureStorage: false };
      },
    });
    const result = await conformance(dir, '--json');
    expect(result.code).toBe(1);
    const check = byId(result.report, 'bundle.host-members');
    expect(check.status).toBe('fail');
    expect(text(check)).toContain('refers to host.fetch, which this manifest does not grant (it needs a permissions.network entry)');
    expect(text(check)).toContain('search threw a TypeError');
  });

  it('ids that change between identical calls fail stable-ids', async () => {
    const bundle = searchPlugin({
      extra: 'var counter = 0;',
      search: "async function search() { counter++; return { items: [{ id: 'b' + counter, title: 'T', authors: [], availability: 'free' }] }; }",
    });
    const { report } = await variant(bundle, ['search']);
    const check = byId(report, 'search.stable-ids');
    expect(check.status).toBe('fail');
    expect(text(check)).toContain('two identical search calls returned different ids');
  });

  it('a plugin that ignores the page token fails paging', async () => {
    const bundle = searchPlugin({
      search: "async function search(q, page) { return { items: [{ id: 'same', title: 'T', authors: [], availability: 'free' }], nextPage: 'p2' }; }",
    });
    const { code, report } = await variant(bundle, ['search']);
    expect(code).toBe(1);
    const check = byId(report, 'search.paging');
    expect(check.status).toBe('fail');
    expect(text(check)).toContain('repeats the id "same" of an earlier page: the plugin ignores the page token it is given');
    expect(text(check)).toContain('returned the page token "p2" that page 1 returned already');
  });

  const chargeFixtures = {
    'fixtures/pay.json': JSON.stringify({
      format: 1,
      fixtures: [{ request: { method: 'POST', url: 'https://api.example.org/charge' }, response: { status: 200, body: { json: { ok: true } } } }],
    }),
  };
  const accountWith = (acquire: string): string =>
    [
      'var calls = 0;',
      'async function getAccount() { return { signedIn: false }; }',
      'async function signIn() {}',
      'async function signOut() {}',
      acquire,
    ].join('\n');

  it('a repeated confirmation token that sends a different charge fails acquire-idempotency', async () => {
    const bundle = accountWith(
      "async function acquire(id, method, options) { calls++; await host.fetch('https://api.example.org/charge', { method: 'POST', body: JSON.stringify({ n: calls }) }); return { status: 'owned' }; }",
    );
    const { report } = await variant(bundle, ['account'], { files: { ...chargeFixtures, ...noSignIn } });
    const check = byId(report, 'account.acquire-idempotency');
    expect(check.status).toBe('fail');
    expect(text(check)).toContain('same confirmation token sent different charging requests');
    // It also charged without a token.
    expect(byId(report, 'account.acquire-requires-token').status).toBe('fail');
  });

  it('a token used as the idempotency key passes both checks', async () => {
    const bundle = accountWith(
      [
        'async function acquire(id, method, options) {',
        "  if (!options || !options.confirmationToken) throw host.PluginError('network', 'no token');",
        "  await host.fetch('https://api.example.org/charge', { method: 'POST', headers: { 'Idempotency-Key': options.confirmationToken } });",
        "  return { status: 'owned' };",
        '}',
      ].join('\n'),
    );
    const { report } = await variant(bundle, ['account'], { files: { ...chargeFixtures, ...noSignIn } });
    expect(byId(report, 'account.acquire-idempotency').status).toBe('pass');
    expect(byId(report, 'account.acquire-requires-token').status).toBe('pass');
    expect(report?.checks.filter((c) => c.id.startsWith('account.') && c.status === 'fail')).toEqual([]);
  });

  it('acquire that opens a sign-in is warned about: the app opens no sheet then', async () => {
    const bundle = accountWith("async function acquire() { await host.auth.openSignIn({ url: 'https://login.example.org/' }); return { status: 'owned' }; }");
    const { report } = await variant(bundle, ['account'], { files: noSignIn });
    const check = byId(report, 'account.sign-in');
    expect(text(check)).toContain('acquire called host.auth.openSignIn');
    expect(check.status).not.toBe('fail');
    // The host's own error, passed on, is a proper answer.
    expect(byId(report, 'account.error-taxonomy').status).toBe('pass');
  });

  it('getAccount that still says signed in after signOut and the wipe fails sign-out', async () => {
    const bundle = [
      'async function getAccount() { return { signedIn: true, creditBalance: 1 }; }',
      'async function signIn() {}',
      'async function signOut() {}',
      "async function acquire() { return { status: 'owned' }; }",
    ].join('\n');
    const { report } = await variant(bundle, ['account'], { files: noSignIn });
    const check = byId(report, 'account.sign-out');
    expect(check.status).toBe('fail');
    expect(text(check)).toContain('still reports signedIn: true');
  });
});

// Secret settings (host API 1.1, add-librivox-debrid 1.7). The suite has no settings check of its own: each probe plugin
// writes what it saw from `host.settings` into a fetch URL, and the fixture for the expected URL answers only when every
// observation is right. A host that leaked the key, or a plugin that got a value where it should get null, requests a
// URL no fixture answers and fails bundle.fixtures with that URL. Values are TEST-KEY only.
const secretFixture = (...urls: string[]): string =>
  JSON.stringify({ format: 1, fixtures: urls.map((url) => ({ request: { method: 'GET', url }, response: { status: 200, body: { json: {} } } })) });

const routeSetting = {
  key: 'downloadRoute',
  label: 'Download route',
  type: 'enum',
  default: 'direct',
  options: [
    { value: 'direct', label: 'Direct' },
    { value: 'torbox', label: 'TorBox' },
  ],
};
const secretSetting = { key: 'torboxApiKey', label: 'TorBox API key', type: 'secret', default: '' };

const apiManifest = (apiVersion: '1.0' | '1.1', settings: unknown[]) => (m: Record<string, unknown>) => {
  m['apiVersion'] = apiVersion;
  m['capabilities'] = ['search'];
  m['permissions'] = { network: ['api.example.org'], secureStorage: false };
  m['settings'] = settings;
};

/** Reads the secret three ways (secret, get, all), refuses an undeclared and a non-secret key, then requests a URL that says what it saw. */
const SECRET_PROBE = [
  'async function refusal(read) {',
  "  try { await read(); return 'accepted'; } catch (e) { return e.code === 'plugin-fault' && e.reason === 'invalid-argument' ? 'refused' : 'other'; }",
  '}',
  'async function search() {',
  "  const key = await host.settings.secret('torboxApiKey');",
  "  const got = await host.settings.get('torboxApiKey');",
  '  const all = await host.settings.all();',
  "  const undeclared = await refusal(() => host.settings.secret('nope'));",
  "  const plain = await refusal(() => host.settings.secret('downloadRoute'));",
  "  const url = 'https://api.example.org/v1/probe?key=' + (key === null ? 'none' : key) + '&get=' + (got === null ? 'none' : got)",
  "    + '&all=' + (all.torboxApiKey === undefined ? 'absent' : 'present') + '&undeclared=' + undeclared + '&plain=' + plain;",
  '  await host.fetch(url);',
  "  return { items: [{ id: 'b1', title: 'A Book', authors: ['An Author'], availability: 'free' }] };",
  '}',
].join('\n');

/** A project for `bundle` with the given manifest changes and files (the fixture's own inputs are left out). */
async function secretVariant(bundle: string, options: Pick<ProjectOptions, 'manifest' | 'files'>): Promise<Outcome> {
  const getDetails = "async function getDetails(id) { return { id: id, title: 'A Book', authors: ['An Author'], availability: 'free' }; }";
  return conformance(writeProject({ ...options, bundle: `${bundle}\n${getDetails}`, inputs: false }), '--json');
}

describe('secret settings (host API 1.1)', () => {
  const probe = 'https://api.example.org/v1/probe?';
  const refusals = '&undeclared=refused&plain=refused';

  it('a 1.1 plugin reads a set secret, gets get and all without it, and is refused for an undeclared or non-secret key', async () => {
    const { code, report } = await secretVariant(SECRET_PROBE, {
      manifest: apiManifest('1.1', [routeSetting, secretSetting]),
      files: {
        'conformance.json': JSON.stringify({ format: 1, settings: { torboxApiKey: 'TEST-KEY' } }),
        'fixtures/probe.json': secretFixture(`${probe}key=TEST-KEY&get=none&all=absent${refusals}`),
      },
    });
    expect(code, JSON.stringify(report?.checks.filter((c) => c.status !== 'pass'), null, 2)).toBe(0);
    expect(byId(report, 'bundle.fixtures').status).toBe('pass');
    expect(byId(report, 'search.result-shape').status).toBe('pass');
    expect(byId(report, 'search.error-taxonomy').status).toBe('pass');
  });

  it('an unset secret reads as null through secret and get, and the probe still sees it absent from all', async () => {
    const { code, report } = await secretVariant(SECRET_PROBE, {
      manifest: apiManifest('1.1', [routeSetting, secretSetting]),
      files: {
        'conformance.json': JSON.stringify({ format: 1 }),
        'fixtures/probe.json': secretFixture(`${probe}key=none&get=none&all=absent${refusals}`),
      },
    });
    expect(code).toBe(0);
    expect(byId(report, 'bundle.fixtures').status).toBe('pass');
  });

  it('a fixture that expects the secret in get and all fails bundle.fixtures, with the requested URL redacted', async () => {
    const { code, report } = await secretVariant(SECRET_PROBE, {
      manifest: apiManifest('1.1', [routeSetting, secretSetting]),
      files: {
        'conformance.json': JSON.stringify({ format: 1, settings: { torboxApiKey: 'TEST-KEY' } }),
        // A wrong expectation: the probe asks for get=none and all=absent, so this fixture never answers it.
        'fixtures/probe.json': secretFixture(`${probe}key=TEST-KEY&get=TEST-KEY&all=present${refusals}`),
      },
    });
    expect(code).toBe(1);
    const fixtures = byId(report, 'bundle.fixtures');
    expect(fixtures.status).toBe('fail');
    expect(text(fixtures)).toContain(`no fixture answers GET ${probe}key=[REDACTED]&get=none&all=absent${refusals}`);
  });

  it('a 1.0 plugin does not see the secret member: the guarded probe takes the absent branch and passes', async () => {
    const guarded = [
      'async function search() {',
      "  const member = typeof host.settings.secret === 'function' ? 'present' : 'absent';",
      "  await host.fetch('https://api.example.org/v1/probe?member=' + member);",
      "  return { items: [{ id: 'b1', title: 'A Book', authors: ['An Author'], availability: 'free' }] };",
      '}',
    ].join('\n');
    const { code, report } = await secretVariant(guarded, {
      manifest: apiManifest('1.0', [routeSetting]),
      files: { 'conformance.json': JSON.stringify({ format: 1 }), 'fixtures/probe.json': secretFixture(`${probe}member=absent`) },
    });
    expect(code).toBe(0);
    expect(byId(report, 'bundle.fixtures').status).toBe('pass');
  });

  it('a 1.0 plugin that calls the secret member unguarded fails error-taxonomy: the call is a TypeError', async () => {
    const unguarded = "async function search() { await host.settings.secret('torboxApiKey'); return { items: [] }; }";
    const { code, report } = await secretVariant(unguarded, {
      manifest: apiManifest('1.0', [routeSetting]),
      files: { 'conformance.json': JSON.stringify({ format: 1 }) },
    });
    expect(code).toBe(1);
    const taxonomy = byId(report, 'search.error-taxonomy');
    expect(taxonomy.status).toBe('fail');
    expect(text(taxonomy)).toContain('TypeError');
  });
});

describe('the command', () => {
  it('exits 2 when there is no bundle, the bundle is stale, or the manifest is invalid', async () => {
    const dir = writeProject({ inputs: false });
    writeFileSync(join(dir, 'plugin.js'), `${fixturePluginSource()}\n// edited`);
    const stale = await conformance(dir);
    expect(stale.code).toBe(2);
    expect(stale.err).toContain('does not match bundle.sha256');
    expect(stale.out).toBe('');

    const noBundle = writeProject({ inputs: false });
    writeFileSync(join(noBundle, 'manifest.json'), readFileSync(join(noBundle, 'manifest.json'), 'utf8').replace('plugin.js', 'missing.js'));
    expect((await conformance(noBundle)).err).toContain('the bundle missing.js does not exist');

    const invalid = writeProject({ inputs: false });
    writeFileSync(join(invalid, 'manifest.json'), '{}');
    const result = await conformance(invalid);
    expect(result.code).toBe(2);
    expect(result.err).toContain('problem(s)');
  });

  it('builds first unless told not to; a project without source tests its bundle', async () => {
    const dir = writeProject();
    let out = '';
    const code = await runAsync(['test', '--conformance', dir], { out: (t) => (out += t), err: () => undefined });
    expect(code).toBe(0);
    expect(out).toContain('Conformant');
  });

  it('exits 2 for bad usage, an unreadable configuration or unreadable fixtures', async () => {
    const dir = writeProject();
    const io = (): { out: string; err: string; io: { out(t: string): void; err(t: string): void } } => {
      const o = { out: '', err: '', io: { out: (t: string) => void (o.out += t), err: (t: string) => void (o.err += t) } };
      return o;
    };
    const a = io();
    expect(await runAsync(['test', dir, 'other'], a.io)).toBe(2);
    expect(a.err).toContain('test takes at most one path');
    const b = io();
    expect(await runAsync(['test', '--conformance', '--bogus'], b.io)).toBe(2);
    expect(b.err).toContain('unknown option --bogus');
    const c = io();
    expect(await runAsync(['test', '--conformance', dir, 'other'], c.io)).toBe(2);
    const bad = join(dir, 'bad.json');
    writeFileSync(bad, '{"format": 2}');
    const d = io();
    expect(await runAsync(['test', '--conformance', '--no-build', dir, '--config', bad], d.io)).toBe(2);
    expect(d.err).toContain('conformance.json: format: unsupported format 2');
    const e = io();
    expect(await runAsync(['test', '--conformance', '--no-build', dir, '--config', join(dir, 'missing.json')], e.io)).toBe(2);
    writeFileSync(join(dir, 'fixtures', 'broken.json'), '{');
    const f = io();
    expect(await runAsync(['test', '--conformance', '--no-build', dir], f.io)).toBe(2);
    expect(f.err).toContain('broken.json');
  });

  it('is not run synchronously, and shows in the help as implemented', () => {
    let err = '';
    expect(run(['test', '--conformance'], { out: () => undefined, err: (t) => (err += t) })).toBe(2);
    expect(err).toContain('runs asynchronously');
    let out = '';
    run(['--help'], { out: (t) => (out += t), err: () => undefined });
    expect(out).toMatch(/\n {2}test\n/);
  });

  it('the JSON report holds one object per check with a stable id, status, details and warnings', async () => {
    const result = await conformance(writeProject(), '--json');
    const first = (result.report as ConformanceReport).checks[0] as CheckResult;
    expect(Object.keys(first).sort()).toEqual(['description', 'details', 'id', 'status', 'warnings']);
    expect(JSON.parse(result.out)).toMatchObject({ format: 1, ok: true });
  });

  it('a failing report lists the failure under its capability with what to do', async () => {
    const dir = writeProject({ inputs: false, bundle: searchPlugin({ search: "async function search() { throw 'boom'; }" }), manifest: asCapabilities('search') });
    const result = await conformance(dir);
    expect(result.code).toBe(1);
    expect(result.out).toMatch(/\nsearch\n/);
    expect(result.out).toContain('FAIL  search.error-taxonomy');
    expect(result.out).toContain('Report failures with throw host.PluginError(code, message)');
    expect(result.out).toMatch(/Not conformant: \d+ passed, 1 failed/);
  });
});

describe('conformance.json', () => {
  it('has defaults and strict members', () => {
    const config = parseConformanceConfig(undefined);
    expect(config.search.queries).toEqual([{ text: 'test' }]);
    expect(config.account.signIn).toBe(true);
    expect(() => parseConformanceConfig('{"nope": 1}')).toThrow(ConformanceConfigError);
    expect(() => parseConformanceConfig('{"nope": 1}')).toThrow(/nope: unknown member \(allowed: format, settings/);
    expect(() => parseConformanceConfig('{"search": {"pages": 99}}')).toThrow(/search\.pages: expected an integer from 1 to 20/);
    expect(() => parseConformanceConfig('{"errors": [{"entry": "search"}]}')).toThrow(/errors\[0\]\.expect: expected an object/);
    expect(() => parseConformanceConfig('[')).toThrow(/not valid JSON/);
  });

  it('parses every section', () => {
    const config = parseConformanceConfig(
      JSON.stringify({
        format: 1,
        settings: { pageSize: 5 },
        secureStorage: { accessToken: 'abc' },
        search: { queries: [{ text: 'a', author: 'b' }], pages: 2, detailsId: 'x' },
        source: { id: 's' },
        account: { signIn: false, callbackQuery: 'code=1', acquire: { id: 'y' } },
        metadata: { queries: [{ title: 't', authors: ['a'], isbn: '1' }] },
        progress: { entries: [{ bookId: 'b', positionSeconds: 3, finished: true, updatedAt: '2026-01-01T00:00:00Z' }] },
        texts: { query: { text: 't', language: 'en' }, pages: 2, downloads: [{ id: 'i', format: 'txt' }] },
        errors: [{ entry: 'search', args: [{ text: 'x' }, null], expect: { code: 'network', retryAfterSeconds: 1 } }],
      }),
    );
    expect(config.account).toEqual({ signIn: false, callbackQuery: 'code=1', acquireId: 'y' });
    expect(config.texts.downloads).toEqual([{ id: 'i', format: 'txt' }]);
    expect(config.errors[0]?.expect).toEqual({ code: 'network', retryAfterSeconds: 1 });
  });
});

describe('host member scan', () => {
  it('knows every member of host API 1.0 that the types declare', () => {
    const docs = fileURLToPath(new URL('../../../docs/plugins', import.meta.url));
    const roots = new Set(hostMemberNames(layoutFor(docs)).map((name) => name.replace(/^host\./, '').split('.')[0]));
    expect([...roots].sort()).toEqual([...HOST_ROOTS].sort());
  });

  it('finds members named in code, not in comments or after a dot', () => {
    const source = ['// host.fetch in a comment', 'const x = host.secureStorage.get("k");', ' * host.settings in a doc comment', 'other.host.storage.get();'].join('\n');
    expect(referencedHostMembers(source)).toEqual(['secureStorage']);
  });
});
