// The mock host's `fetch` (task REF-112): fixture replay, unmatched-request
// failure, record mode with secret redaction, and the app's request rules run
// through the shared fetch-safety vectors. Spec: plugin-sdk "Mock host with
// recorded HTTP fixtures".
//
// Vector sections run through the mock: urlCases, equivalentUrlCases,
// redirectCases, redirectChainCases, headerCases, methodCases, userAgentCases.
// `addressCases` do not apply: the mock never resolves a name or connects, so
// there is no resolved address to vet (their rules are the app's; the mock's
// record mode does not vet addresses either, see mock-fetch.ts).
import { Buffer } from 'node:buffer';
import { createServer, type IncomingMessage, type Server } from 'node:http';
import type { AddressInfo } from 'node:net';
import { mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { HarnessEngine } from '../src/harness/engine.js';
import { type Fixture, FixtureError, parseFixtureFile } from '../src/harness/fixtures.js';
import {
  FetchFailure,
  type LiveTransport,
  MOCK_FETCH_MEMBERS,
  MockFetch,
  type MockFetchOptions,
  nodeTransport,
  RecordModeError,
  type RecordEvent,
  recordModeRequested,
  UnmatchedRequestError,
} from '../src/harness/mock-fetch.js';
import { REDACTED, secretForms } from '../src/harness/redact.js';
import { getLimits, type Limits } from '../src/policy/limits.js';
import { casesOf, loadVectors, type VectorCase } from '../src/testing/vectors.js';

const limits = getLimits();
const dirs: string[] = [];

function tempDir(): string {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-mock-fetch-'));
  dirs.push(dir);
  return dir;
}
afterAll(() => {
  for (const dir of dirs) rmSync(dir, { recursive: true, force: true });
});

/** Fixtures from plain objects, through the real file parser. */
function fixtures(...list: unknown[]): Fixture[] {
  return parseFixtureFile(JSON.stringify({ format: 1, fixtures: list }), 'inline.json');
}

function get(url: string, body: unknown = '', extra: Record<string, unknown> = {}): unknown {
  return { request: { method: 'GET', url }, response: { status: 200, body, ...extra } };
}

function mock(list: readonly Fixture[], options: Partial<MockFetchOptions> = {}): MockFetch {
  return new MockFetch({ allowlist: ['example.org', '*.example.net'], fixtures: list, appVersion: '1.2.3', pluginId: 'org.example.alpha', ...options });
}

async function failureOf(p: Promise<unknown>): Promise<FetchFailure> {
  try {
    await p;
  } catch (e) {
    if (e instanceof FetchFailure) return e;
    throw e;
  }
  throw new Error('expected the fetch to fail');
}

function withLimits(change: (copy: { fetch: Record<string, number>; sandbox: Record<string, number> }) => void): Limits {
  const copy = structuredClone(limits) as unknown as { fetch: Record<string, number>; sandbox: Record<string, number> };
  change(copy);
  return copy as unknown as Limits;
}

// ---------------------------------------------------------------------------------------------
describe('replay', () => {
  it('answers a request from its fixture with the app\'s response shape, offline', async () => {
    const m = mock(fixtures(get('https://example.org/api', 'recorded-body', { headers: { 'Content-Type': 'text/plain', 'X-Multi': ['a', 'b'], 'Set-Cookie': 'sid=1' } })));
    await expect(m.fetch(['https://example.org/api'])).resolves.toEqual({
      status: 200,
      headers: { 'content-type': 'text/plain', 'x-multi': 'a, b' },
      url: 'https://example.org/api',
      body: 'recorded-body',
    });
    expect(m.unmatched).toEqual([]);
  });

  it('matches the method', async () => {
    const m = mock(fixtures({ request: { method: 'POST', url: 'https://example.org/a' }, response: { status: 201 } }));
    expect((await m.fetch(['https://example.org/a', { method: 'post' }]))['status']).toBe(201);
    expect((await failureOf(m.fetch(['https://example.org/a']))).reason).toBe('no-fixture');
  });

  it('normalises the URL: host case, trailing dot, port 443, fragment, query order and escape case', async () => {
    const m = mock(fixtures(get('https://example.org/p%2fq?b=2&a=1', 'ok')));
    for (const url of [
      'https://EXAMPLE.org./p%2Fq?a=1&b=2',
      'https://example.org:443/p%2Fq?b=2&a=1#frag',
      'HTTPS://example.org/p%2Fq?a=1&b=2',
    ]) {
      expect((await m.fetch([url]))['body'], url).toBe('ok');
    }
    expect((await failureOf(m.fetch(['https://example.org/p%2Fq?a=1&b=3']))).reason).toBe('no-fixture');
    expect((await failureOf(m.fetch(['https://example.org/p%2Fq?a=1']))).reason).toBe('no-fixture');
    expect((await failureOf(m.fetch(['https://example.org/p%2Fq/']))).reason).toBe('no-fixture');
  });

  it('answers the response url as the app reports it (final URL, no fragment, normalised host)', async () => {
    const m = mock(fixtures(get('https://example.org/x?q=1', '')));
    expect((await m.fetch(['https://EXAMPLE.org/x?q=1#top']))['url']).toBe('https://example.org/x?q=1');
  });

  it('matches only the headers the fixture lists, case-insensitively on names', async () => {
    const m = mock(
      fixtures({ request: { method: 'GET', url: 'https://example.org/h', headers: { accept: 'application/json' } }, response: { status: 200, body: 'ok' } }),
    );
    expect((await m.fetch(['https://example.org/h', { headers: { Accept: 'application/json', 'X-Other': '1' } }]))['body']).toBe('ok');
    expect((await failureOf(m.fetch(['https://example.org/h']))).reason).toBe('no-fixture');
    expect((await failureOf(m.fetch(['https://example.org/h', { headers: { Accept: 'text/html' } }]))).reason).toBe('no-fixture');
  });

  it('matches the host-set User-Agent when a fixture pins it', async () => {
    const m = mock(fixtures({ request: { method: 'GET', url: 'https://example.org/ua', headers: { 'user-agent': 'Golpo/1.2.3 (plugin org.example.alpha)' } }, response: { status: 200 } }));
    expect((await m.fetch(['https://example.org/ua']))['status']).toBe(200);
  });

  it('matches bodies: text, base64, JSON by value, form fields in any order', async () => {
    const m = mock(
      fixtures(
        { request: { method: 'POST', url: 'https://example.org/t', body: 'plain' }, response: { status: 200, body: 'text' } },
        { request: { method: 'POST', url: 'https://example.org/b', body: { base64: 'AQID' } }, response: { status: 200, body: 'bytes' } },
        { request: { method: 'POST', url: 'https://example.org/j', body: { json: { a: 1, b: [true, null] } } }, response: { status: 200, body: 'json' } },
        { request: { method: 'POST', url: 'https://example.org/f', body: { form: [['a', '1'], ['b', 'x y']] } }, response: { status: 200, body: 'form' } },
        { request: { method: 'POST', url: 'https://example.org/n' }, response: { status: 200, body: 'any' } },
      ),
    );
    const post = (path: string, body: unknown): Promise<Record<string, unknown>> => m.fetch([`https://example.org/${path}`, { method: 'POST', body }]);
    expect((await post('t', 'plain'))['body']).toBe('text');
    expect((await post('b', { base64: Buffer.from([1, 2, 3]).toString('base64') }))['body']).toBe('bytes');
    expect((await post('j', '{"b": [true, null], "a": 1}'))['body']).toBe('json');
    expect((await post('f', 'b=x+y&a=1'))['body']).toBe('form');
    expect((await post('n', 'whatever'))['body']).toBe('any');
    expect((await failureOf(post('t', 'other'))).reason).toBe('no-fixture');
    expect((await failureOf(post('b', { base64: 'AQIE' }))).reason).toBe('no-fixture');
    expect((await failureOf(post('j', '{"a":2,"b":[true,null]}'))).reason).toBe('no-fixture');
    expect((await failureOf(post('j', 'not json'))).reason).toBe('no-fixture');
    expect((await failureOf(post('f', 'a=1'))).reason).toBe('no-fixture');
  });

  it('treats [REDACTED] in a fixture as any value, so a recorded fixture still matches', async () => {
    const m = mock(
      fixtures({
        request: {
          method: 'POST',
          url: `https://example.org/login?q=1&token=${REDACTED}`,
          headers: { authorization: REDACTED },
          body: { json: { user: 'bob', password: REDACTED } },
        },
        response: { status: 200, body: 'in' },
      }),
    );
    const call = (token: string, auth: string | undefined, password: string): Promise<Record<string, unknown>> =>
      m.fetch([`https://example.org/login?token=${token}&q=1`, { method: 'POST', ...(auth === undefined ? {} : { headers: { Authorization: auth } }), body: JSON.stringify({ user: 'bob', password }) }]);
    expect((await call('abc', 'Bearer x', 'pw'))['body']).toBe('in');
    expect((await call('def', 'Basic y', 'other'))['body']).toBe('in');
    expect((await failureOf(call('abc', undefined, 'pw'))).reason).toBe('no-fixture'); // the header must be present
  });

  it('plays fixtures for one request in file order, then repeats the last', async () => {
    const m = mock(fixtures(get('https://example.org/seq', 'first'), get('https://example.org/seq', 'second'), get('https://example.org/other', 'x')));
    const bodies: unknown[] = [];
    for (let i = 0; i < 4; i++) bodies.push((await m.fetch(['https://example.org/seq']))['body']);
    expect(bodies).toEqual(['first', 'second', 'second', 'second']);
  });

  it('records every hop it looked up (what a server would have seen)', async () => {
    const m = mock(fixtures(get('https://example.org/x', 'a')));
    await m.fetch(['https://example.org/x', { headers: { 'X-A': ' 1 ' } }]);
    expect(m.requests).toEqual([
      { method: 'GET', url: 'https://example.org/x', headers: { 'user-agent': 'Golpo/1.2.3 (plugin org.example.alpha)', 'x-a': '1' }, body: undefined },
    ]);
  });
});

describe('response shape and limits', () => {
  it('returns text, json and bytes as the app does', async () => {
    const m = mock(
      fixtures(
        get('https://example.org/j', { json: { n: [1, 2] } }, { headers: { 'content-type': 'application/json' } }),
        get('https://example.org/b', { base64: 'AAEC/w==' }),
        get('https://example.org/l', { base64: '/w==' }, { headers: { 'content-type': 'text/plain; charset=ISO-8859-1' } }),
        get('https://example.org/bom', { base64: '77u/aGk=' }),
        get('https://example.org/bad', { base64: '/w==' }),
      ),
    );
    expect((await m.fetch(['https://example.org/j', { responseType: 'json' }]))['body']).toEqual({ n: [1, 2] });
    expect((await m.fetch(['https://example.org/j']))['body']).toBe('{"n":[1,2]}');
    expect((await m.fetch(['https://example.org/b', { responseType: 'bytes' }]))['body']).toBe('AAEC/w==');
    expect((await m.fetch(['https://example.org/l']))['body']).toBe('ÿ');
    expect((await m.fetch(['https://example.org/bom']))['body']).toBe('hi');
    expect((await m.fetch(['https://example.org/bad']))['body']).toBe('�');
    expect((await failureOf(m.fetch(['https://example.org/bad', { responseType: 'json' }]))).reason).toBe('invalid-json');
  });

  it('gives null for the empty JSON body of a HEAD or a 204', async () => {
    const m = mock(fixtures({ request: { method: 'HEAD', url: 'https://example.org/h' }, response: { status: 200 } }, get('https://example.org/e', '')));
    expect((await m.fetch(['https://example.org/h', { method: 'HEAD', responseType: 'json' }]))['body']).toBeNull();
    expect((await failureOf(m.fetch(['https://example.org/e', { responseType: 'json' }]))).reason).toBe('invalid-json');
  });

  it('returns 4xx and 5xx and unfollowed 3xx as answers, never as errors', async () => {
    const m = mock(
      fixtures(
        { request: { method: 'GET', url: 'https://example.org/404' }, response: { status: 404, body: 'nope' } },
        { request: { method: 'GET', url: 'https://example.org/503' }, response: { status: 503 } },
        { request: { method: 'GET', url: 'https://example.org/300' }, response: { status: 300, headers: { location: '/x' } } },
        { request: { method: 'GET', url: 'https://example.org/noloc' }, response: { status: 302 } },
      ),
    );
    for (const [path, status] of [['404', 404], ['503', 503], ['300', 300], ['noloc', 302]] as const) {
      expect((await m.fetch([`https://example.org/${path}`]))['status']).toBe(status);
    }
  });

  it('refuses a response over the limit: the lower of the fetch cap and the bridge limit, both from limits.json', async () => {
    const big = { base64: Buffer.alloc(limits.sandbox.maxPluginValueBytes + 1, 97).toString('base64') };
    const m = mock(fixtures(get('https://example.org/big', big), get('https://example.org/ok', 'x'.repeat(100))));
    expect((await failureOf(m.fetch(['https://example.org/big']))).reason).toBe('response-too-large');
    const small = mock(fixtures(get('https://example.org/ok', 'x'.repeat(100))), { limits: withLimits((l) => (l.fetch['fetchMaxResponseBytes'] = 50)) });
    expect((await failureOf(small.fetch(['https://example.org/ok']))).reason).toBe('response-too-large');
  });

  it('refuses a result that does not fit the bridge even when the body does', async () => {
    const m = mock(fixtures(get('https://example.org/ok', 'x'.repeat(100))), { resultLimitBytes: 170 });
    expect((await m.fetch(['https://example.org/ok']))['status']).toBe(200);
    const tight = mock(fixtures(get('https://example.org/ok', 'x'.repeat(100))), { resultLimitBytes: 120 });
    expect((await failureOf(tight.fetch(['https://example.org/ok', { responseType: 'bytes' }]))).reason).toBe('response-too-large');
  });

  it('refuses JSON deeper or longer than the bridge allows', async () => {
    const deep = (n: number): unknown => (n === 0 ? [] : [deep(n - 1)]);
    const m = mock(
      fixtures(
        get('https://example.org/deep', { json: deep(limits.sandbox.maxPluginValueDepth) }),
        get('https://example.org/many', { json: new Array(limits.sandbox.maxPluginValueItems + 1).fill(0) }),
        get('https://example.org/fine', { json: deep(3) }),
      ),
    );
    expect((await failureOf(m.fetch(['https://example.org/deep', { responseType: 'json' }]))).reason).toBe('response-too-large');
    expect((await failureOf(m.fetch(['https://example.org/many', { responseType: 'json' }]))).reason).toBe('response-too-large');
    expect((await m.fetch(['https://example.org/fine', { responseType: 'json' }]))['status']).toBe(200);
  });
});

describe('argument rules of the app', () => {
  const m = mock(fixtures(get('https://example.org/a', 'ok')));
  const invalid = async (...args: unknown[]): Promise<void> => {
    const e = await failureOf(m.fetch(args));
    expect([e.code, e.reason]).toEqual(['plugin-fault', 'invalid-request']);
  };

  it.each([
    ['no arguments', []],
    ['three arguments', ['https://example.org/a', {}, 1]],
    ['a non-string URL', [5]],
    ['options that are not an object', ['https://example.org/a', 'x']],
    ['an array as options', ['https://example.org/a', []]],
    ['an unknown option (a typo must not drop a credential)', ['https://example.org/a', { header: { Authorization: 'x' } }]],
    ['a method that is not a string', ['https://example.org/a', { method: 1 }]],
    ['headers that are not an object', ['https://example.org/a', { headers: 'x' }]],
    ['a header value that is not a string', ['https://example.org/a', { headers: { A: 1 } }]],
    ['a body that is a number', ['https://example.org/a', { method: 'POST', body: 1 }]],
    ['a body object with another member', ['https://example.org/a', { method: 'POST', body: { base64: 'AA==', x: 1 } }]],
    ['a body that is not base64', ['https://example.org/a', { method: 'POST', body: { base64: '!!' } }]],
    ['a body on GET', ['https://example.org/a', { body: 'x' }]],
    ['an empty body on HEAD', ['https://example.org/a', { method: 'HEAD', body: '' }]],
    ['an unknown responseType', ['https://example.org/a', { responseType: 'blob' }]],
  ] as const)('refuses %s with plugin-fault invalid-request', async (_name, args) => {
    await invalid(...args);
  });

  it('accepts null for options and members left unset, as the bridge delivers them', async () => {
    expect((await m.fetch(['https://example.org/a', null]))['status']).toBe(200);
    expect((await m.fetch(['https://example.org/a', { method: null, headers: null, body: null, responseType: null }]))['status']).toBe(200);
  });

  it('applies the argument rules before any URL or fixture question', async () => {
    const m = mock(fixtures(get('https://example.org/a', 'ok')));
    const e = await failureOf(m.fetch(['http://evil.example/', { nope: 1 }]));
    expect(e.reason).toBe('invalid-request');
    expect(m.requests).toEqual([]);
  });
});

describe('simulated failures', () => {
  it.each([
    ['timeout'],
    ['tls-failed'],
    ['connect-failed'],
    ['dns-failed'],
    ['protocol-error'],
    ['offline'],
  ])('a fixture can fail with network reason %s', async (reason) => {
    const m = mock(fixtures({ request: { method: 'GET', url: 'https://example.org/f' }, failure: { reason } }));
    const e = await failureOf(m.fetch(['https://example.org/f']));
    expect([e.code, e.reason]).toEqual(['network', reason]);
  });

  it('fails a redirect hop and a sequence in order', async () => {
    const m = mock(
      fixtures(
        { request: { method: 'GET', url: 'https://example.org/f' }, failure: { reason: 'timeout' } },
        get('https://example.org/f', 'recovered'),
      ),
    );
    expect((await failureOf(m.fetch(['https://example.org/f']))).reason).toBe('timeout');
    expect((await m.fetch(['https://example.org/f']))['body']).toBe('recovered');
  });
});

describe('unmatched requests', () => {
  it('rejects the plugin, lists the request and makes the test fail with a diagnostic naming the closest fixtures', async () => {
    const m = mock(
      fixtures(
        get('https://example.org/api?q=1', 'a'),
        { request: { method: 'POST', url: 'https://example.org/api?q=1' }, response: { status: 200 } },
        get('https://example.org/other', 'b'),
      ),
    );
    const e = await failureOf(m.fetch(['https://example.org/api?q=2&access_token=top-secret-token-value', { headers: { Authorization: 'Bearer top-secret-token-value' } }]));
    expect([e.code, e.reason]).toEqual(['plugin-fault', 'no-fixture']);
    expect(e.message).toContain('GET https://example.org/api?q=2&access_token=[REDACTED]');
    expect(() => m.assertNoUnmatched()).toThrow(UnmatchedRequestError);
    let text = '';
    try {
      m.assertNoUnmatched();
    } catch (err) {
      text = (err as Error).message;
    }
    expect(text).toContain('No recorded fixture matches GET https://example.org/api?q=2&access_token=[REDACTED]');
    expect(text).toContain('Closest fixtures');
    expect(text).toContain('record` option of MockHost');
    expect(text).not.toContain('--record');
    expect(text).toContain('GET https://example.org/api?q=1 (inline.json)');
    expect(text).toMatch(/query parameters .* are not/);
    expect(text).toContain('method POST is not GET');
    expect(text).toContain('Write a fixture for it by hand');
    expect(text).not.toContain('top-secret-token-value');
    expect(m.requests).toHaveLength(1); // looked up, never sent anywhere
  });

  it('says so when there are no fixtures at all, and passes when nothing was unmatched', async () => {
    const m = mock([], { fixturesDir: join(tempDir(), 'none') });
    await failureOf(m.fetch(['https://example.org/missing']));
    expect(m.unmatched[0]?.diagnostic).toContain('There are no fixtures in');
    expect(() => mock([]).assertNoUnmatched()).not.toThrow();
  });

  it('keeps the test failing when the plugin swallows the rejection (end to end)', async () => {
    const m = mock([]);
    const engine = await HarnessEngine.load(
      `async function search() { try { await host.fetch('https://example.org/missing'); } catch (e) { return 'swallowed'; } }`,
      { entryPoints: ['search'], hostMembers: MOCK_FETCH_MEMBERS, onHostCall: m.onHostCall },
    );
    try {
      await expect(engine.call('search')).resolves.toBe('swallowed');
      expect(() => m.assertNoUnmatched()).toThrow(/GET https:\/\/example\.org\/missing/);
    } finally {
      await engine.dispose();
    }
  });
});

describe('fixture files', () => {
  const doc = (fixturesList: unknown, format: unknown = 1): string => JSON.stringify({ format, fixtures: fixturesList });
  const good = { request: { method: 'GET', url: 'https://example.org/a' }, response: { status: 200 } };

  it('reads a valid file and keeps the source for diagnostics', () => {
    const [f] = parseFixtureFile(doc([good]), 'f.json');
    expect(f?.request.method).toBe('GET');
    expect(f?.source).toBe('f.json');
  });

  it.each([
    ['not JSON', '{', /f\.json: not valid JSON/],
    ['an array', '[]', /f\.json: expected an object/],
    ['an unknown format version', doc([good], 2), /f\.json: unsupported fixture format 2: this SDK reads format 1; update golpo-plugin or record the fixtures again/],
    ['a missing format', JSON.stringify({ fixtures: [] }), /unsupported fixture format undefined/],
    ['an unknown top-level field', JSON.stringify({ format: 1, fixtures: [], extra: 1 }), /unknown field "extra"/],
    ['an unknown request field', doc([{ ...good, request: { ...good.request, extra: 1 } }]), /fixtures\[0\]\.request: unknown field "extra"/],
    ['an unknown response field', doc([{ ...good, response: { status: 200, extra: 1 } }]), /fixtures\[0\]\.response: unknown field "extra"/],
    ['an unknown fixture field', doc([{ ...good, extra: 1 }]), /fixtures\[0\]: unknown field "extra"/],
    ['no response and no failure', doc([{ request: good.request }]), /give exactly one of "response" and "failure"/],
    ['both a response and a failure', doc([{ ...good, failure: { reason: 'timeout' } }]), /give exactly one/],
    ['a lower-case method', doc([{ ...good, request: { method: 'get', url: good.request.url } }]), /request\.method: expected one of/],
    ['a method the app refuses', doc([{ ...good, request: { method: 'TRACE', url: good.request.url } }]), /request\.method: expected one of/],
    ['a plain http URL', doc([{ ...good, request: { method: 'GET', url: 'http://example.org/' } }]), /request\.url: expected an https URL/],
    ['a URL with userinfo', doc([{ ...good, request: { method: 'GET', url: 'https://u:p@example.org/' } }]), /request\.url: expected an https URL/],
    ['a status outside 100 to 599', doc([{ ...good, response: { status: 99 } }]), /response\.status/],
    ['a non-integer status', doc([{ ...good, response: { status: 200.5 } }]), /response\.status/],
    ['an unknown failure reason', doc([{ request: good.request, failure: { reason: 'domain-not-allowed' } }]), /failure\.reason: expected one of timeout/],
    ['a header name in upper case', doc([{ ...good, request: { ...good.request, headers: { Accept: 'x' } } }]), /not a header name in lower case/],
    ['a header value that is not a string', doc([{ ...good, request: { ...good.request, headers: { accept: 1 } } }]), /request\.headers\.accept: expected a string/],
    ['a body with two forms', doc([{ ...good, response: { status: 200, body: { json: 1, base64: 'AA==' } } }]), /exactly one of/],
    ['a bad base64 body', doc([{ ...good, response: { status: 200, body: { base64: '%%' } } }]), /standard base64/],
    ['a form in a response', doc([{ ...good, response: { status: 200, body: { form: [] } } }]), /unknown body form "form"/],
    ['a bad form pair', doc([{ ...good, request: { ...good.request, body: { form: [['a']] } } }]), /form\[0\]/],
  ])('rejects %s with a clear message', (_name, text, message) => {
    expect(() => parseFixtureFile(text, 'f.json')).toThrow(FixtureError);
    expect(() => parseFixtureFile(text, 'f.json')).toThrow(message);
  });

  it('loads a directory in file-name order and names the bad file', () => {
    const dir = tempDir();
    writeFileSync(join(dir, 'b.json'), doc([get('https://example.org/b', 'b')]));
    writeFileSync(join(dir, 'a.json'), doc([get('https://example.org/a', 'a')]));
    writeFileSync(join(dir, 'notes.txt'), 'ignored');
    const m = new MockFetch({ allowlist: ['example.org'], fixturesDir: dir });
    expect(m).toBeInstanceOf(MockFetch);
    writeFileSync(join(dir, 'c.json'), doc([], 9));
    expect(() => new MockFetch({ allowlist: ['example.org'], fixturesDir: dir })).toThrow(/c\.json: unsupported fixture format 9/);
  });

  it('treats a missing directory as no fixtures', () => {
    expect(new MockFetch({ allowlist: ['example.org'], fixturesDir: join(tempDir(), 'absent') })).toBeInstanceOf(MockFetch);
  });
});

// ---------------------------------------------------------------------------------------------
// The shared fetch-safety vectors (tools/plugin-fixtures/vectors/fetch-safety.json).

const vectors = loadVectors('fetch-safety');
const world = vectors.header['world'] as {
  allowlist: string[];
  urlAllowlist: string[];
  appVersion: string;
  pluginId: string;
  defaultUserAgent: string;
  redirectUrl: string;
  headerRequest: { url: string; method: string; body: string };
  methodUrl: string;
  userAgentUrl: string;
};
const METHODS = ['DELETE', 'GET', 'HEAD', 'OPTIONS', 'PATCH', 'POST', 'PUT'];

interface Expected {
  ok: boolean;
  code?: string;
  reason?: string;
  host?: string;
  header?: string;
  received?: string;
}
const expectedOf = (c: VectorCase): Expected => c['expected'] as Expected;

/** A mock for the vector world with fixtures answering `urls` for every method. */
function vectorMock(allowlist: string[], urls: unknown[]): MockFetch {
  return new MockFetch({ allowlist, fixtures: fixtures(...urls), appVersion: world.appVersion, pluginId: world.pluginId });
}

function answerAll(url: string, response: Record<string, unknown>): unknown[] {
  return METHODS.map((method) => ({ request: { method, url }, response }));
}

async function outcome(p: Promise<unknown>): Promise<{ ok: true } | { ok: false; code: string; reason: string }> {
  try {
    await p;
    return { ok: true };
  } catch (e) {
    if (e instanceof FetchFailure && e.reason !== 'no-fixture') return { ok: false, code: e.code, reason: e.reason };
    if (e instanceof FetchFailure) return { ok: true }; // the request got as far as asking for a fixture
    throw e;
  }
}

describe('shared fetch-safety vectors', () => {
  it('assumes the limits the SDK has', () => {
    const f = limits.fetch;
    expect(vectors.limits).toMatchObject({
      fetchMaxRedirects: f.fetchMaxRedirects,
      fetchMaxRequestHeaders: f.fetchMaxRequestHeaders,
      fetchMaxRequestHeaderBytes: f.fetchMaxRequestHeaderBytes,
      fetchMaxUrlLength: f.fetchMaxUrlLength,
      fetchMaxUserAgentChars: f.fetchMaxUserAgentChars,
    });
  });

  describe('urlCases: refused before any fixture is consulted', () => {
    for (const c of casesOf(vectors, 'urlCases')) {
      it(c.name, async () => {
        const m = vectorMock(world.urlAllowlist, []);
        const e = await failureOf(m.fetch([c['url']]));
        expect({ ok: false, code: e.code, reason: e.reason }).toEqual(expectedOf(c));
        expect(m.requests).toHaveLength(0); // no fixture lookup, so no connection in the app
      });
    }
  });

  describe('equivalentUrlCases: exactly the expected host is reached', () => {
    for (const c of casesOf(vectors, 'equivalentUrlCases')) {
      it(c.name, async () => {
        const m = vectorMock(world.urlAllowlist, []);
        const e = await failureOf(m.fetch([c['url']]));
        expect(e.reason).toBe('no-fixture'); // it passed every check and asked for a fixture
        expect(m.requests).toHaveLength(1);
        expect(new URL(m.requests[0]?.url ?? '').hostname).toBe(expectedOf(c).host);
      });
    }
  });

  describe('redirectCases: a Location is re-checked, nothing else is reached', () => {
    for (const c of casesOf(vectors, 'redirectCases')) {
      it(c.name, async () => {
        const m = vectorMock(world.allowlist, answerAll(world.redirectUrl, { status: 302, headers: { location: c['location'] } }));
        const result = await outcome(m.fetch([world.redirectUrl]));
        const expected = expectedOf(c);
        if (!expected.ok) {
          expect(result).toEqual({ ok: false, code: expected.code, reason: expected.reason });
          expect(m.requests).toHaveLength(1); // only the first URL was looked up
        } else {
          expect(result).toEqual({ ok: true });
          expect(m.requests).toHaveLength(2);
          const reached = (c['reaches'] as string | null) ?? new URL(world.redirectUrl).hostname;
          expect(new URL(m.requests[1]?.url ?? '').hostname).toBe(reached);
        }
      });
    }
  });

  describe('redirectChainCases: hop count, method and header rules, consumed fixtures', () => {
    interface Hop {
      url: string;
      status: number;
      location?: string;
      body?: string;
    }
    interface Seen {
      url: string;
      method: string;
      body?: string;
      headers?: Record<string, string | null>;
    }
    for (const c of casesOf(vectors, 'redirectChainCases')) {
      it(c.name, async () => {
        const request = c['request'] as { url: string; method?: string; headers?: Record<string, string>; body?: string };
        const server = c['server'] as Hop[];
        const list = server.flatMap((hop) =>
          answerAll(hop.url, {
            status: hop.status,
            ...(hop.location === undefined ? {} : { headers: { location: hop.location } }),
            body: hop.body ?? '',
          }),
        );
        const m = vectorMock(world.allowlist, list);
        const options: Record<string, unknown> = {};
        if (request.method !== undefined) options['method'] = request.method;
        if (request.headers !== undefined) options['headers'] = request.headers;
        if (request.body !== undefined) options['body'] = request.body;
        const result = await outcome(m.fetch([request.url, options]));
        const expected = expectedOf(c);
        if (expected.ok) expect(result).toEqual({ ok: true });
        else expect(result).toEqual({ ok: false, code: expected.code, reason: expected.reason });
        expect(m.unmatched).toEqual([]);
        const received = c['received'] as Seen[];
        expect(m.requests.length, 'consumed fixtures').toBe(received.length);
        received.forEach((want, i) => {
          const got = m.requests[i];
          expect(got?.url, `hop ${i} url`).toBe(want.url);
          expect(got?.method, `hop ${i} method`).toBe(want.method);
          if (want.body !== undefined) expect(got?.body ?? '', `hop ${i} body`).toBe(want.body);
          for (const [name, value] of Object.entries(want.headers ?? {})) {
            expect(got?.headers[name] ?? null, `hop ${i} header ${name}`).toBe(value);
          }
        });
        if (expected.ok) {
          const last = server[server.length - 1] as Hop;
          const answer = await vectorMock(world.allowlist, list).fetch([request.url, options]);
          expect(answer['status']).toBe(last.status);
          expect(answer['body']).toBe(last.body ?? '');
        }
      });
    }
  });

  describe('headerCases: refused before any fixture, or sent / stripped as the app does', () => {
    const { url, method, body } = world.headerRequest;
    for (const c of casesOf(vectors, 'headerCases')) {
      it(c.name, async () => {
        const m = vectorMock(world.allowlist, [{ request: { method, url }, response: { status: 200 } }]);
        const headers = c['headers'] as Record<string, string>;
        const result = await outcome(m.fetch([url, { method, body, headers }]));
        const expected = expectedOf(c);
        if (!expected.ok) {
          expect(result).toEqual({ ok: false, code: expected.code, reason: expected.reason });
          expect(m.requests).toHaveLength(0);
          return;
        }
        expect(result).toEqual({ ok: true });
        expect(m.requests, 'one request').toHaveLength(1);
        const sent = m.requests[0]?.headers ?? {};
        const given = Object.entries(headers).find(([name]) => name.toLowerCase() === expected.header);
        if (expected.received === 'sent') expect(sent[expected.header as string]).toBe((given?.[1] as string).trim());
        else {
          expect(sent[expected.header as string]).not.toBe(given?.[1]);
          expect(Object.keys(sent).filter((n) => n.startsWith('proxy-'))).toEqual([]);
        }
        // nothing is injected: only the plugin's kept headers and the User-Agent
        const kept = Object.keys(headers).map((n) => n.toLowerCase()).filter((n) => n === expected.header && expected.received === 'sent');
        expect(Object.keys(sent).filter((n) => n !== 'user-agent' && !kept.includes(n) && !(n in lowerKeys(headers)))).toEqual([]);
      });
    }
  });

  describe('methodCases', () => {
    for (const c of casesOf(vectors, 'methodCases')) {
      it(c.name, async () => {
        const m = vectorMock(world.allowlist, answerAll(world.methodUrl, { status: 200 }));
        const result = await outcome(m.fetch([world.methodUrl, { method: c['method'] }]));
        const expected = expectedOf(c);
        if (!expected.ok) {
          expect(result).toEqual({ ok: false, code: expected.code, reason: expected.reason });
          expect(m.requests).toHaveLength(0);
        } else {
          expect(result).toEqual({ ok: true });
          expect(m.requests.map((r) => r.method)).toEqual([expected.received]);
        }
      });
    }
  });

  describe('userAgentCases', () => {
    for (const c of casesOf(vectors, 'userAgentCases')) {
      it(c.name, async () => {
        const m = vectorMock(world.allowlist, answerAll(world.userAgentUrl, { status: 200 }));
        const ua = c['userAgent'] as string | null;
        await m.fetch([world.userAgentUrl, ua === null ? {} : { headers: { 'User-Agent': ua } }]);
        const expected = expectedOf(c);
        expect(m.requests).toHaveLength(1);
        expect(m.requests[0]?.headers['user-agent']).toBe(expected.received === 'sent' ? ua : world.defaultUserAgent);
      });
    }
  });

  it('addressCases need a resolver and a connection: not applicable to a mock that never leaves the process', () => {
    expect(casesOf(vectors, 'addressCases').length).toBeGreaterThan(0);
  });
});

function lowerKeys(headers: Record<string, string>): Record<string, true> {
  return Object.fromEntries(Object.keys(headers).map((k) => [k.toLowerCase(), true as const]));
}

// ---------------------------------------------------------------------------------------------
// Record mode, against a loopback server (never the real network).

interface Seen {
  method: string;
  url: string;
  headers: IncomingMessage['headers'];
  body: string;
}

let server: Server;
let port = 0;
const seen: Seen[] = [];
const SECRETS = {
  bearer: 'sk-live-0123456789abcdef',
  cookie: 'session-cookie-value',
  token: 'secret-access-token',
  refresh: 'secret-refresh-token',
  password: 'hunter2-password',
  apiKey: 'key-abcdef-123456',
  declared: 'declared secret with spaces',
  setCookie: 'server-session-id-998877',
};

beforeAll(async () => {
  server = createServer((req, res) => {
    const chunks: Buffer[] = [];
    req.on('data', (c: Buffer) => chunks.push(c));
    req.on('end', () => {
      seen.push({ method: req.method ?? '', url: req.url ?? '', headers: req.headers, body: Buffer.concat(chunks).toString('utf8') });
      const url = req.url ?? '';
      if (url.startsWith('/login')) {
        res.writeHead(200, {
          'Content-Type': 'application/json',
          'Set-Cookie': [`sid=${SECRETS.setCookie}; HttpOnly; Path=/`, 'theme=dark'],
          'X-Api-Key': SECRETS.apiKey,
          'X-Request-Date': 'kept',
          Date: 'Thu, 01 Jan 2026 00:00:00 GMT',
        });
        res.end(
          JSON.stringify({
            access_token: SECRETS.token,
            refreshToken: SECRETS.refresh,
            user: { name: 'bob', key: '/works/OL1W', password: SECRETS.password },
            echo: `Bearer ${SECRETS.bearer}`,
            note: `declared ${SECRETS.declared} inside`,
            count: 3,
          }),
        );
      } else if (url.startsWith('/redirect')) {
        res.writeHead(302, { Location: `https://example.org/login?token=${SECRETS.token}&x=1` });
        res.end();
      } else if (url.startsWith('/big')) {
        res.writeHead(200);
        res.end(Buffer.alloc(5000, 97));
      } else if (url.startsWith('/slow')) {
        setTimeout(() => res.end('late'), 2000).unref();
      } else {
        res.writeHead(200, { 'Content-Type': 'text/plain' });
        res.end(`plain ${url}`);
      }
    });
  });
  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
  port = (server.address() as AddressInfo).port;
});
afterAll(async () => {
  server.closeAllConnections();
  await new Promise<void>((resolve) => server.close(() => resolve()));
});

/** The loopback stand-in for the Internet: the real Node transport, host and scheme rewritten to the test server. */
const viaLoopback: LiveTransport = (request, lim) => nodeTransport({ ...request, url: request.url.replace(/^https:\/\/[^/]+/, `http://127.0.0.1:${port}`) }, lim);

function recorder(dir: string, extra: Partial<MockFetchOptions> = {}, events: RecordEvent[] = []): MockFetch {
  return new MockFetch({
    allowlist: ['example.org'],
    fixturesDir: dir,
    appVersion: '1.2.3',
    pluginId: 'org.example.alpha',
    record: { transport: viaLoopback, env: {}, onEvent: (e) => events.push(e), secrets: [SECRETS.declared] },
    ...extra,
  });
}

function allText(dir: string): string {
  return readdirSync(dir)
    .sort()
    .map((f) => readFileSync(join(dir, f), 'utf8'))
    .join('\n');
}

const loginArgs = (): unknown[] => [
  `https://example.org/login?q=books&api_key=${SECRETS.apiKey}&access_token=${SECRETS.token}`,
  {
    method: 'POST',
    headers: { Authorization: `Bearer ${SECRETS.bearer}`, Cookie: `session=${SECRETS.cookie}; theme=dark`, 'Content-Type': 'application/json', 'X-Trace': 'trace-1' },
    body: JSON.stringify({ username: 'bob', password: SECRETS.password, nested: { client_secret: SECRETS.declared } }),
  },
];

describe('record mode', () => {
  it('is off by default and when CI is set, and needs a directory', () => {
    expect(recordModeRequested(false, {})).toBe(false);
    expect(recordModeRequested(true, {})).toBe(true);
    expect(recordModeRequested(false, { GOLPO_RECORD: '1' })).toBe(true);
    expect(recordModeRequested(false, { GOLPO_RECORD: 'no' })).toBe(false);
    const make = (env: Record<string, string>, allowInCi?: boolean): MockFetch =>
      new MockFetch({ allowlist: ['example.org'], fixturesDir: tempDir(), record: { env, ...(allowInCi === undefined ? {} : { allowInCi }) } });
    expect(() => make({ CI: 'true' })).toThrow(RecordModeError);
    expect(() => make({ CI: '1' })).toThrow(/off in CI/);
    expect(() => make({ CI: 'true', GOLPO_RECORD_ALLOW_CI: '1' })).not.toThrow();
    expect(() => make({ CI: 'true' }, true)).not.toThrow();
    expect(() => make({ CI: 'false' })).not.toThrow();
    expect(() => make({})).not.toThrow();
    expect(() => new MockFetch({ allowlist: ['example.org'], record: { env: {} } })).toThrow(/fixtures directory/);
  });

  it('records a response, then replay answers the same request offline', async () => {
    const dir = tempDir();
    const events: RecordEvent[] = [];
    const live = await recorder(dir, {}, events).fetch(['https://example.org/plain?z=1']);
    expect(live['body']).toBe('plain /plain?z=1');
    expect(events).toHaveLength(1);
    expect(events[0]).toMatchObject({ request: 'GET https://example.org/plain?z=1', status: 200 });
    const files = readdirSync(dir);
    expect(files).toHaveLength(1);
    expect(files[0]).toMatch(/^get-example\.org-[0-9a-f]{8}\.json$/);

    seen.length = 0;
    const replay = new MockFetch({ allowlist: ['example.org'], fixturesDir: dir });
    expect(await replay.fetch(['https://example.org/plain?z=1'])).toEqual(live);
    expect(seen).toEqual([]); // replay made no connection
  });

  it('sends the request as the app would: the plugin headers and body arrive at the server', async () => {
    seen.length = 0;
    await recorder(tempDir()).fetch(loginArgs());
    expect(seen).toHaveLength(1);
    expect(seen[0]?.headers['authorization']).toBe(`Bearer ${SECRETS.bearer}`);
    expect(seen[0]?.headers['user-agent']).toBe('Golpo/1.2.3 (plugin org.example.alpha)');
    expect(seen[0]?.url).toContain(`access_token=${SECRETS.token}`);
    expect(JSON.parse(seen[0]?.body ?? '')).toMatchObject({ password: SECRETS.password });
  });

  it('removes every secret from the fixture, the events and the results of diagnostics, in every spelling', async () => {
    const dir = tempDir();
    const events: RecordEvent[] = [];
    const m = recorder(dir, {}, events);
    const url = `https://example.org/login?q=books&api_key=${SECRETS.apiKey}&access_token=${SECRETS.token}&p=${encodeURIComponent(SECRETS.declared)}`;
    const args = loginArgs();
    args[0] = url;
    const result = await m.fetch(args);
    expect(result['status']).toBe(200);

    const written = allText(dir);
    const everywhere = `${written}\n${JSON.stringify(events)}`;
    for (const [name, secret] of Object.entries(SECRETS)) {
      for (const form of secretForms(secret)) expect(everywhere.includes(form), `${name} as ${form}`).toBe(false);
    }
    expect(written).toContain(REDACTED);
    const doc = JSON.parse(written) as { fixtures: { request: Record<string, unknown>; response: Record<string, unknown> }[] };
    const [f] = doc.fixtures;
    expect(f?.request['headers']).toEqual({ authorization: REDACTED, 'content-type': 'application/json', cookie: REDACTED, 'x-trace': 'trace-1' });
    expect(String(f?.request['url'])).toBe(`https://example.org/login?q=books&api_key=${REDACTED}&access_token=${REDACTED}&p=${REDACTED}`);
    expect(f?.request['body']).toEqual({ json: { username: 'bob', password: REDACTED, nested: { client_secret: REDACTED } } });
    const response = f?.response as { headers: Record<string, unknown>; body: { json: Record<string, unknown> } };
    expect(response.headers['set-cookie']).toEqual([REDACTED, REDACTED]);
    expect(response.headers['x-api-key']).toBe(REDACTED);
    expect(response.headers['x-request-date']).toBe('kept');
    expect(response.headers).not.toHaveProperty('date');
    expect(response.headers).not.toHaveProperty('content-length');
    expect(response.body.json).toEqual({
      access_token: REDACTED,
      refreshToken: REDACTED,
      user: { name: 'bob', key: '/works/OL1W', password: REDACTED }, // `key` is data in a JSON record, a secret only as a parameter
      echo: REDACTED, // an echoed credential is scrubbed wherever it appears
      note: `declared ${REDACTED} inside`,
      count: 3,
    });
  });

  it('keeps recorded fixtures matchable by a request that carries other secret values, and replays them', async () => {
    const dir = tempDir();
    await recorder(dir).fetch(loginArgs());
    const replay = new MockFetch({ allowlist: ['example.org'], fixturesDir: dir });
    const args = [
      'https://example.org/login?q=books&access_token=other-1&api_key=other-2',
      {
        method: 'POST',
        headers: { Authorization: 'Bearer another-token-value', Cookie: 'x=y', 'Content-Type': 'application/json', 'X-Trace': 'trace-1' },
        body: JSON.stringify({ username: 'bob', password: 'different', nested: { client_secret: 'zzz' } }),
      },
    ];
    const answer = await replay.fetch(args);
    expect(answer['status']).toBe(200);
    expect((JSON.parse(answer['body'] as string) as { access_token: string }).access_token).toBe(REDACTED);
    expect((answer['headers'] as Record<string, string>)['set-cookie']).toBeUndefined(); // dropped as in the app
    // but a different non-secret value still does not match
    const other = JSON.parse(JSON.stringify(args)) as [string, { body: string }];
    other[1].body = JSON.stringify({ username: 'alice', password: 'x', nested: { client_secret: 'y' } });
    expect((await failureOf(replay.fetch(other))).reason).toBe('no-fixture');
  });

  it('writes deterministic files: the same run twice gives identical bytes', async () => {
    const a = tempDir();
    const b = tempDir();
    for (const dir of [a, b]) await recorder(dir).fetch(loginArgs());
    expect(readdirSync(a)).toEqual(readdirSync(b));
    expect(allText(a)).toBe(allText(b));
    expect(allText(a).endsWith('}\n')).toBe(true);
    expect(allText(a)).not.toMatch(/\d{4}-\d{2}-\d{2}T/); // no timestamps
  });

  it('re-recording replaces the file; a repeated request within one run extends it as a sequence', async () => {
    const dir = tempDir();
    const first = recorder(dir);
    await first.fetch(['https://example.org/plain']);
    await first.fetch(['https://example.org/plain']);
    expect((JSON.parse(allText(dir)) as { fixtures: unknown[] }).fixtures).toHaveLength(2);
    await recorder(dir).fetch(['https://example.org/plain']);
    expect((JSON.parse(allText(dir)) as { fixtures: unknown[] }).fixtures).toHaveLength(1);
  });

  it('records a redirect hop by hop, redacting the token in the Location, and replay follows it', async () => {
    const dir = tempDir();
    const events: RecordEvent[] = [];
    const live = await recorder(dir, {}, events).fetch(['https://example.org/redirect']);
    expect(live['status']).toBe(200);
    expect(events.map((e) => e.status)).toEqual([302, 200]);
    expect(allText(dir)).not.toContain(SECRETS.token);
    const replay = new MockFetch({ allowlist: ['example.org'], fixturesDir: dir });
    const again = await replay.fetch(['https://example.org/redirect']);
    expect(again['status']).toBe(200);
    expect(replay.requests).toHaveLength(2);
  });

  it('applies the app\'s rules before any real request: off the allowlist, plain http and a bad header never reach the transport', async () => {
    const dir = tempDir();
    const calls: string[] = [];
    const m = new MockFetch({
      allowlist: ['example.org'],
      fixturesDir: dir,
      record: { env: {}, transport: (r) => (calls.push(r.url), Promise.reject(new Error('must not be called'))) },
    });
    for (const [args, reason] of [
      [['https://evil.example/'], 'domain-not-allowed'],
      [['http://example.org/'], 'insecure-scheme'],
      [['https://127.0.0.1/'], 'domain-not-allowed'],
      [['https://example.org:8443/'], 'domain-not-allowed'],
      [['https://example.org/', { headers: { 'X-A': 'a\r\nb: c' } }], 'invalid-request'],
    ] as const) {
      expect((await failureOf(m.fetch(args))).reason).toBe(reason);
    }
    expect(calls).toEqual([]);
    expect(readdirSync(dir)).toEqual([]);
  });

  it('re-checks a redirect to another host in record mode and never contacts it', async () => {
    const calls: string[] = [];
    const m = new MockFetch({
      allowlist: ['example.org'],
      fixturesDir: tempDir(),
      record: {
        env: {},
        transport: (r) => {
          calls.push(r.url);
          return Promise.resolve({ status: 302, headers: { location: ['https://evil.example/steal'] }, body: new Uint8Array(0) });
        },
      },
    });
    expect((await failureOf(m.fetch(['https://example.org/a']))).reason).toBe('domain-not-allowed');
    expect(calls).toEqual(['https://example.org/a']);
  });

  it('records a response whose failure is a network error as the app maps it, and writes nothing', async () => {
    const dir = tempDir();
    const m = recorder(dir, { record: { env: {}, transport: () => Promise.reject(new FetchFailure('network', 'connect-failed')) } });
    expect((await failureOf(m.fetch(['https://example.org/x']))).reason).toBe('connect-failed');
    expect(readdirSync(dir)).toEqual([]);
  });

  it('stores binary responses as base64 and plain text as text', async () => {
    const dir = tempDir();
    const m = new MockFetch({
      allowlist: ['example.org'],
      fixturesDir: dir,
      record: {
        env: {},
        transport: (r) =>
          Promise.resolve({ status: 200, headers: {}, body: r.url.endsWith('/bin') ? Uint8Array.from([0xff, 0xfe, 0x00]) : new TextEncoder().encode('héllo') }),
      },
    });
    await m.fetch(['https://example.org/bin']);
    await m.fetch(['https://example.org/txt']);
    const text = allText(dir);
    expect(text).toContain('"base64": "//4A"');
    expect(text).toContain('"body": "héllo"');
  });
});

describe('the Node transport (record mode\'s real network path), against loopback', () => {
  const lim = { maxBytes: 1000, deadlineMs: 5000 };
  const url = (path: string): string => `http://127.0.0.1:${port}${path}`;

  it('returns status, lower-case headers and every Set-Cookie, without following redirects', async () => {
    const login = await nodeTransport({ method: 'GET', url: url('/login'), headers: {}, body: undefined }, { maxBytes: 100000, deadlineMs: 5000 });
    expect(login.status).toBe(200);
    expect(login.headers['set-cookie']).toHaveLength(2);
    expect(login.headers['content-type']).toEqual(['application/json']);
    const redirect = await nodeTransport({ method: 'GET', url: url('/redirect'), headers: {}, body: undefined }, lim);
    expect(redirect.status).toBe(302);
    expect(redirect.headers['location']).toEqual([`https://example.org/login?token=${SECRETS.token}&x=1`]);
  });

  it('caps the body, maps a timeout and a refused connection to the app\'s reasons', async () => {
    expect((await failureOf(nodeTransport({ method: 'GET', url: url('/big'), headers: {}, body: undefined }, lim))).reason).toBe('response-too-large');
    expect((await failureOf(nodeTransport({ method: 'GET', url: url('/slow'), headers: {}, body: undefined }, { maxBytes: 100, deadlineMs: 100 }))).reason).toBe('timeout');
    const closed = createServer();
    await new Promise<void>((resolve) => closed.listen(0, '127.0.0.1', resolve));
    const dead = (closed.address() as AddressInfo).port;
    await new Promise<void>((resolve) => closed.close(() => resolve()));
    expect((await failureOf(nodeTransport({ method: 'GET', url: `http://127.0.0.1:${dead}/`, headers: {}, body: undefined }, lim))).reason).toBe('connect-failed');
  });

  it('sends the method, headers and body it is given', async () => {
    seen.length = 0;
    await nodeTransport({ method: 'POST', url: url('/echo'), headers: { 'x-a': '1' }, body: new TextEncoder().encode('payload') }, lim);
    expect(seen[0]).toMatchObject({ method: 'POST', body: 'payload' });
    expect(seen[0]?.headers['x-a']).toBe('1');
  });
});

// ---------------------------------------------------------------------------------------------
describe('end to end in the real harness engine', () => {
  const bundle = `
    async function search() {
      const r = await host.fetch('https://example.org/api', { headers: { Accept: 'application/json' } });
      host.log.info('fetched status=' + r.status);
      return { status: r.status, body: r.body, url: r.url, ct: r.headers['content-type'] };
    }
    async function blocked() {
      try { await host.fetch('https://other.example/'); return 'no error'; }
      catch (e) { return { name: e.name, code: e.code, reason: e.reason }; }
    }
    async function plain() {
      try { await host.fetch('http://example.org/'); return 'no error'; }
      catch (e) { return { code: e.code, reason: e.reason }; }
    }
    async function bad() {
      try { await host.fetch('https://example.org/api', { nope: true }); return 'no error'; }
      catch (e) { return { code: e.code, reason: e.reason }; }
    }
    async function failing() {
      try { await host.fetch('https://example.org/down'); return 'no error'; }
      catch (e) { return { code: e.code, reason: e.reason }; }
    }
  `;

  it('gives the plugin the replayed response, and the app\'s errors for refused requests', async () => {
    const m = mock(
      fixtures(
        get('https://example.org/api', '{"a":1}', { headers: { 'content-type': 'application/json' } }),
        { request: { method: 'GET', url: 'https://example.org/down' }, failure: { reason: 'tls-failed' } },
      ),
    );
    const logs: unknown[][] = [];
    const engine = await HarnessEngine.load(bundle, {
      entryPoints: ['search', 'blocked', 'plain', 'bad', 'failing'],
      hostMembers: MOCK_FETCH_MEMBERS,
      onHostCall: m.onHostCall,
      onLog: (e) => logs.push([...e.args]),
    });
    try {
      await expect(engine.call('search')).resolves.toEqual({ status: 200, body: '{"a":1}', url: 'https://example.org/api', ct: 'application/json' });
      expect(logs).toEqual([['fetched status=200']]);
      await expect(engine.call('blocked')).resolves.toEqual({ name: 'PluginError', code: 'network', reason: 'domain-not-allowed' });
      await expect(engine.call('plain')).resolves.toEqual({ code: 'network', reason: 'insecure-scheme' });
      await expect(engine.call('bad')).resolves.toEqual({ code: 'plugin-fault', reason: 'invalid-request' });
      await expect(engine.call('failing')).resolves.toEqual({ code: 'network', reason: 'tls-failed' });
      expect(m.requests.map((r) => r.url)).toEqual(['https://example.org/api', 'https://example.org/down']); // refused requests never reached a fixture
      expect(m.unmatched).toEqual([]);
    } finally {
      await engine.dispose();
    }
  });
});
