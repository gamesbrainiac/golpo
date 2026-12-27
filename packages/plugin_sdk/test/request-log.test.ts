// The mock host's request log (task NRL-301, plugin-sdk "Request log in the test harness"): one entry per request,
// redirect hop and refused request, the words of the app, secrets removed, no durations, and the report of a failed
// conformance check that lists them. Values that look like secrets are TEST-KEY only.
import { describe, expect, it } from 'vitest';
import { runAsync } from '../src/cli.js';
import type { ConformanceReport } from '../src/conformance/index.js';
import { MAX_REPORTED_REQUESTS } from '../src/conformance/report.js';
import type { HarnessEngine } from '../src/harness/engine.js';
import { type Fixture, parseFixtureFile } from '../src/harness/fixtures.js';
import { MockHost, type ManifestJson } from '../src/harness/mock-host.js';
import { REQUEST_LOG_MAX_ENTRIES } from '../src/harness/request-log.js';
import { writeProject } from './support/conformance-project.js';

const manifest = (extra: Partial<ManifestJson> = {}): ManifestJson => ({
  id: 'org.example.logger',
  apiVersion: '1.3',
  capabilities: ['search'],
  permissions: { network: ['api.example.org'] },
  settings: [{ key: 'apiKey', type: 'secret', default: '' }],
  ...extra,
});

const fixtures = (...list: unknown[]): Fixture[] => parseFixtureFile(JSON.stringify({ format: 1, fixtures: list }), 'fixtures/inline.json');
const answer = (url: string, extra: Record<string, unknown> = {}, method = 'GET', request: Record<string, unknown> = {}): unknown => ({
  request: { method, url, ...request },
  response: { status: 200, headers: { 'Content-Type': 'application/json' }, body: { json: { ok: true } }, ...extra },
});

/** Runs `body` as the plugin's `search`; returns what it returned or threw as `{ code, reason }`. */
async function run(host: MockHost, body: string): Promise<unknown> {
  const engine: HarnessEngine = await host.load(`async function search() { try { ${body} } catch (e) { return { code: e.code, reason: e.reason }; } }`, {
    entryPoints: ['search'],
  });
  try {
    return await engine.call('search');
  } finally {
    await engine.dispose();
  }
}

describe('request log of the mock host', () => {
  it('writes one entry per request with the fields of the app and no duration', async () => {
    const host = new MockHost({ manifest: manifest(), fixtures: fixtures(answer('https://api.example.org/v1/items?q=cats')) });
    await run(host, "await host.fetch('https://api.example.org/v1/items?q=cats'); return 1;");
    const [entry, ...rest] = host.requestLog.entries;
    expect(rest).toEqual([]);
    expect(entry).toMatchObject({
      kind: 'request',
      v: 1,
      seq: 1,
      purpose: 'fetch',
      method: 'GET',
      url: 'https://api.example.org/v1/items?q=cats',
      status: 200,
      contentType: 'application/json',
      sent: 0,
      level: 'info',
    });
    expect(entry?.received).toBeGreaterThan(0);
    expect(entry).not.toHaveProperty('ms');
    expect(entry).not.toHaveProperty('stage');
    expect(entry?.message).toMatch(/^GET https:\/\/api\.example\.org\/v1\/items\?q=cats, status 200, \d+ bytes$/);
    expect(host.requestLog.lines()).toEqual([`[info] ${entry?.message}`]);
  });

  it('counts the bytes of a request body and warns about an error status', async () => {
    const host = new MockHost({
      manifest: manifest(),
      fixtures: fixtures(answer('https://api.example.org/v1/post', { status: 503, body: 'down' }, 'POST')),
    });
    await run(host, "await host.fetch('https://api.example.org/v1/post', { method: 'POST', body: 'abcd' }); return 1;");
    expect(host.requestLog.entries[0]).toMatchObject({ method: 'POST', status: 503, sent: 4, received: 4, level: 'warn' });
    expect(host.requestLog.entries[0]).not.toHaveProperty('stage');
  });

  it('writes an entry for every redirect hop, numbered from 1', async () => {
    const host = new MockHost({
      manifest: manifest(),
      fixtures: fixtures(
        answer('https://api.example.org/a', { status: 302, headers: { Location: '/b' }, body: '' }),
        answer('https://api.example.org/b', { status: 301, headers: { Location: 'https://api.example.org/c' }, body: '' }),
        answer('https://api.example.org/c', { body: 'done' }),
      ),
    });
    await run(host, "await host.fetch('https://api.example.org/a'); return 1;");
    expect(host.requestLog.entries.map((e) => [e.hop, e.status, e.url])).toEqual([
      [undefined, 302, 'https://api.example.org/a'],
      [1, 301, 'https://api.example.org/b'],
      [2, 200, 'https://api.example.org/c'],
    ]);
    expect(host.requestLog.entries[1]?.message).toMatch(/^Redirect 1: GET https:\/\/api\.example\.org\/b, status 301/);
  });

  it('writes a refused entry for a redirect to a host that is not in the manifest', async () => {
    const host = new MockHost({
      manifest: manifest(),
      fixtures: fixtures(answer('https://api.example.org/a', { status: 302, headers: { Location: 'https://elsewhere.example.net/x' }, body: '' })),
    });
    expect(await run(host, "await host.fetch('https://api.example.org/a'); return 1;")).toMatchObject({ reason: 'domain-not-allowed' });
    expect(host.requestLog.entries.map((e) => [e.hop, e.stage, e.cause, e.url])).toEqual([
      [undefined, undefined, undefined, 'https://api.example.org/a'],
      [1, 'refused', 'host-not-in-manifest', 'https://elsewhere.example.net/x'],
    ]);
    expect(host.requestLog.entries[1]?.detail).toBe('elsewhere.example.net is missing from permissions.network');
  });

  it('writes the refused request with the cause of the rule: host, address, scheme, port', async () => {
    const host = new MockHost({ manifest: manifest(), fixtures: [] });
    await run(host, "await host.fetch('https://other.example.org/v1/items'); return 1;");
    await run(host, "await host.fetch('https://user:pw@api.example.org/'); return 1;");
    await run(host, "await host.fetch('http://api.example.org/'); return 1;");
    await run(host, "await host.fetch('https://api.example.org:8443/x'); return 1;");
    await run(host, "await host.fetch('https://api.example.org/a b'); return 1;");
    const entries = host.requestLog.entries;
    expect(entries.map((e) => [e.stage, e.cause])).toEqual([
      ['refused', 'host-not-in-manifest'],
      ['refused', 'bad-address'],
      ['refused', 'insecure-scheme'],
      ['refused', 'port-not-allowed'],
      ['refused', 'bad-address'],
    ]);
    expect(entries[0]).toMatchObject({ level: 'error', sent: 0, detail: 'other.example.org is missing from permissions.network' });
    expect(entries[0]?.message).toBe(
      'GET https://other.example.org/v1/items, nothing was sent. other.example.org is missing from permissions.network',
    );
    // User info of an address never appears.
    expect(entries[1]?.url).toBe('https://api.example.org/');
  });

  it('writes the arguments the host refuses as a refused request with the reason the plugin got', async () => {
    const host = new MockHost({ manifest: manifest(), fixtures: [] });
    await run(host, "await host.fetch('https://api.example.org/', { method: 'TRACE' }); return 1;");
    expect(host.requestLog.entries[0]).toMatchObject({ stage: 'refused', cause: 'invalid-request', method: 'TRACE' });
  });

  it('a request no fixture answers has the cause no-fixture and names the nearest fixture and the difference', async () => {
    const host = new MockHost({
      manifest: manifest(),
      fixtures: fixtures(answer('https://api.example.org/v1/items?q=cats'), answer('https://api.example.org/v1/other')),
    });
    expect(await run(host, "await host.fetch('https://api.example.org/v1/items?q=dogs'); return 1;")).toMatchObject({ reason: 'no-fixture' });
    const [entry] = host.requestLog.entries;
    expect(entry).toMatchObject({
      level: 'error',
      stage: 'refused',
      cause: 'no-fixture',
      url: 'https://api.example.org/v1/items?q=dogs',
      sent: 0,
      nearestFixture: { request: 'GET https://api.example.org/v1/items?q=cats', source: 'fixtures/inline.json' },
    });
    expect(entry?.nearestFixture?.differences).toEqual(['query parameters [["q","cats"]] are not [["q","dogs"]]']);
    expect(entry?.detail).toContain('nearest is GET https://api.example.org/v1/items?q=cats');
    expect(entry?.detail).toContain('query parameters');
  });

  it('names a method or a pinned header as the difference', async () => {
    const host = new MockHost({
      manifest: manifest(),
      fixtures: fixtures(answer('https://api.example.org/v1/x', {}, 'GET', { headers: { accept: 'application/json' } })),
    });
    await run(host, "await host.fetch('https://api.example.org/v1/x'); return 1;");
    await run(host, "await host.fetch('https://api.example.org/v1/x', { method: 'DELETE', headers: { Accept: 'application/json' } }); return 1;");
    const [first, second] = host.requestLog.entries;
    expect(first?.nearestFixture?.differences).toEqual(['the request has no accept header']);
    expect(second?.nearestFixture?.differences).toEqual(['method GET is not DELETE']);
  });

  it('has no nearest fixture when none has the host and path, and says how many there were', async () => {
    const host = new MockHost({ manifest: manifest(), fixtures: fixtures(answer('https://api.example.org/v1/other')) });
    await run(host, "await host.fetch('https://api.example.org/v1/items'); return 1;");
    const [entry] = host.requestLog.entries;
    expect(entry).not.toHaveProperty('nearestFixture');
    expect(entry?.detail).toBe('No fixture answers this request: none of the 1 fixtures has this host and path');
  });

  it('writes a simulated failure with the stage where it ended and the reason as cause', async () => {
    const host = new MockHost({
      manifest: manifest(),
      fixtures: fixtures({ request: { method: 'GET', url: 'https://api.example.org/dns' }, failure: { reason: 'dns-failed' } }),
    });
    await run(host, "await host.fetch('https://api.example.org/dns'); return 1;");
    expect(host.requestLog.entries[0]).toMatchObject({ stage: 'lookup', cause: 'dns-failed', level: 'error', sent: 0 });
  });

  it('keeps at most the bound of the app and drops the oldest', async () => {
    const host = new MockHost({ manifest: manifest(), fixtures: fixtures(answer('https://api.example.org/x')) });
    await run(
      host,
      `for (let i = 0; i < ${REQUEST_LOG_MAX_ENTRIES + 5}; i++) await host.fetch('https://api.example.org/x'); return 1;`,
    );
    expect(host.requestLog.length).toBe(REQUEST_LOG_MAX_ENTRIES);
    expect(host.requestLog.entries[0]?.seq).toBe(6);
  });

  it('a plugin without network permission has an empty log', () => {
    const host = new MockHost({ manifest: manifest({ permissions: {} }) });
    expect(host.requestLog.entries).toEqual([]);
  });
});

describe('secrets in the request log', () => {
  const SECRET = 'TEST-KEY-7f3a9c'; // gitleaks:allow
  const BEARER = 'TEST-BEARER-41d2e8';
  const COOKIE = 'TEST-COOKIE-90b1c7';
  const PARAM = 'TEST-PARAM-55aa12';

  it('hides declared secret settings, Authorization, cookies and secret-named parameters everywhere in an entry', async () => {
    const host = new MockHost({
      manifest: manifest(),
      settings: { apiKey: SECRET },
      // The fixture matches no request, so every field of the failure entry is exercised.
      fixtures: fixtures(answer(`https://api.example.org/v1/items?q=cats&token=${PARAM}`, {}, 'GET', { headers: { 'x-pinned': 'yes' } })),
    });
    await run(
      host,
      `const key = await host.settings.secret('apiKey');
       await host.fetch('https://api.example.org/v1/items?q=cats&token=${PARAM}&x=' + key, { headers: { Authorization: 'Bearer ${BEARER}', Cookie: 'sid=${COOKIE}' } });
       return 1;`,
    );
    await run(host, `await host.fetch('https://user:${BEARER}@api.example.org/a?apikey=${PARAM}&path=${SECRET}'); return 1;`);
    await run(host, `await host.fetch('https://other.example.org/${SECRET}?sig=${PARAM}', { headers: { Authorization: 'Bearer ${BEARER}' } }); return 1;`);
    const everything = JSON.stringify(host.requestLog.entries) + host.requestLog.lines().join('\n');
    for (const secret of [SECRET, BEARER, COOKIE, PARAM]) expect(everything).not.toContain(secret);
    expect(host.requestLog.entries[0]?.url).toBe('https://api.example.org/v1/items?q=cats&token=[REDACTED]&x=[REDACTED]');
    expect(host.requestLog.entries[0]?.nearestFixture?.differences.join(' ')).toContain('[REDACTED]');
    expect(host.requestLog.entries[1]?.url).toBe('https://api.example.org/a?apikey=[REDACTED]&path=[REDACTED]');
    expect(host.requestLog.entries[2]?.url).toBe('https://other.example.org/[REDACTED]?sig=[REDACTED]');
  });

  it('hides a secret the host learned after the request was made', async () => {
    const host = new MockHost({ manifest: manifest(), fixtures: [] });
    await run(host, "await host.fetch('https://api.example.org/v1/items/LATE-SECRET-123456'); return 1;");
    expect(host.requestLog.entries[0]?.url).toContain('LATE-SECRET-123456');
    host.log.addSecret('LATE-SECRET-123456');
    expect(JSON.stringify(host.requestLog.entries)).not.toContain('LATE-SECRET-123456');
  });

  it('a failed conformance check prints requests without secrets', async () => {
    const dir = writeProject({
      inputs: false,
      bundle: `async function search() { await host.fetch('https://api.example.org/v1/find?token=${PARAM}&q=x'); return { items: [] }; }
async function getDetails() { return null; }`,
      manifest: (m) => {
        m['capabilities'] = ['search'];
        delete (m['permissions'] as Record<string, unknown>)['signIn'];
        m['settings'] = [];
      },
      files: { 'conformance.json': JSON.stringify({ format: 1, account: { signIn: false } }) },
    });
    let out = '';
    await runAsync(['test', '--no-build', dir], { out: (t) => (out += t), err: () => undefined });
    expect(out).toContain('bundle.fixtures');
    expect(out).not.toContain(PARAM);
    expect(out).toContain('token=[REDACTED]');
  });
});

describe('golpo-plugin test prints the requests of a failed check', () => {
  const searchPlugin = (fetches: string): string =>
    `${fetches}
async function search() { await get(); return { items: [{ id: 'b1', title: 'A Book', authors: ['An Author'], availability: 'free' }] }; }
async function getDetails(id) { return { id: id, title: 'A Book', authors: ['An Author'], availability: 'free' }; }`;

  const project = (bundle: string, fixtureList: unknown[] = []) =>
    writeProject({
      inputs: false,
      bundle,
      manifest: (m) => {
        m['capabilities'] = ['search'];
        delete (m['permissions'] as Record<string, unknown>)['signIn'];
      },
      files: {
        'conformance.json': JSON.stringify({ format: 1, account: { signIn: false } }),
        'fixtures/all.json': JSON.stringify({ format: 1, fixtures: fixtureList }),
      },
    });

  async function test(dir: string, ...extra: string[]): Promise<{ code: number; out: string }> {
    let out = '';
    const code = await runAsync(['test', '--no-build', dir, ...extra], { out: (t) => (out += t), err: () => undefined });
    return { code, out };
  }

  it('lists the requests in order and names the address that had no fixture', async () => {
    const dir = project(
      searchPlugin(
        `async function get() {
  await host.fetch('https://api.example.org/v1/known');
  await host.fetch('https://api.example.org/v1/search?q=dogs');
}`,
      ),
      [answer('https://api.example.org/v1/known'), answer('https://api.example.org/v1/search?q=cats')],
    );
    const { code, out } = await test(dir);
    expect(code).toBe(1);
    const section = out.slice(out.indexOf('FAIL  bundle.fixtures'));
    expect(section).toContain('no fixture answers GET https://api.example.org/v1/search?q=dogs');
    expect(section).toContain('requests in this check (');
    const known = section.indexOf('GET https://api.example.org/v1/known, status 200');
    const missing = section.indexOf('GET https://api.example.org/v1/search?q=dogs, nothing was sent');
    expect(known).toBeGreaterThan(0);
    expect(missing).toBeGreaterThan(known);
    expect(section).toContain('[refused: no-fixture]');
    expect(section).toContain('the nearest is GET https://api.example.org/v1/search?q=cats');
    expect(section).toContain('it differs: query parameters');
    expect(section).not.toMatch(/\bms\b/);
  });

  it('prints nothing about requests when every test passes', async () => {
    const dir = project(searchPlugin("async function get() { await host.fetch('https://api.example.org/v1/known'); }"), [answer('https://api.example.org/v1/known')]);
    const { code, out } = await test(dir);
    expect(code).toBe(0);
    expect(out).not.toContain('requests in this check');
  });

  it('names a host that is missing from the manifest', async () => {
    const dir = project(searchPlugin("async function get() { await host.fetch('https://api.elsewhere.example.net/v1/x'); }"));
    const { out } = await test(dir);
    expect(out).toContain('GET https://api.elsewhere.example.net/v1/x, nothing was sent [refused: host-not-in-manifest]\n             api.elsewhere.example.net is missing from permissions.network');
  });

  it('lists at most a sensible number and says how many it left out; the JSON report has them all', async () => {
    const total = MAX_REPORTED_REQUESTS + 7;
    const dir = project(
      searchPlugin(`async function get() {
  for (let i = 0; i < ${total}; i++) await host.fetch('https://api.example.org/v1/known');
  await host.fetch('https://api.example.org/v1/unknown');
}`),
      [answer('https://api.example.org/v1/known')],
    );
    const { out } = await test(dir);
    const section = out.slice(out.indexOf('FAIL  bundle.fixtures'));
    // The suite calls search more than once, so the check holds every request of every call.
    const all = Number(/requests in this check \((\d+)\)/.exec(section)?.[1]);
    expect(all).toBeGreaterThan(total + 1);
    expect(section).toContain(`${all - MAX_REPORTED_REQUESTS} earlier requests not shown (--json lists them all)`);
    expect(section.match(/^ {10}\d+\. \[/gm)?.length).toBe(MAX_REPORTED_REQUESTS);
    expect(section).toContain(`${all}. [error] GET https://api.example.org/v1/unknown, nothing was sent`);
    const json = await test(dir, '--json');
    const report = JSON.parse(json.out) as ConformanceReport;
    expect(report.checks.find((c) => c.id === 'bundle.fixtures')?.requests?.length).toBe(all);
    expect(report.checks.find((c) => c.id === 'search.entry-points')?.requests).toBeUndefined();
  });
});
