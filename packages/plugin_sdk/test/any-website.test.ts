// The network permission `*`, any public website (API 1.3): the mock host follows links to hosts nobody listed and
// keeps every other rule of the app, and it still answers from fixtures only.
import { describe, expect, it } from 'vitest';
import { checkContractUrl } from '../src/contracts/url.js';
import { type Fixture, parseFixtureFile } from '../src/harness/fixtures.js';
import { MockFetch, type FetchFailure } from '../src/harness/mock-fetch.js';
import { MockHost } from '../src/harness/mock-host.js';
import { vettedTransport } from '../src/harness/vetted-transport.js';
import { DomainAllowlist, validateAllowlist } from '../src/manifest/allowlist.js';

const START = 'https://api.example.org/f';
const fixture = (url: string, response: object): Fixture =>
  parseFixtureFile(JSON.stringify({ format: 1, fixtures: [{ request: { method: 'GET', url }, response }] }), 'test')[0] as Fixture;
const redirect = (to: string, from = START): Fixture => fixture(from, { status: 302, headers: { location: to }, body: '' });
const answer = (url: string): Fixture => fixture(url, { status: 200, headers: {}, body: 'hello' });
const mock = (fixtures: Fixture[]): MockFetch => new MockFetch({ allowlist: ['*'], fixtures });
const reasonOf = async (run: Promise<unknown>): Promise<string | undefined> => {
  try {
    await run;
    return undefined;
  } catch (e) {
    return (e as FetchFailure).reason;
  }
};

const REFUSED: readonly (readonly [string, string])[] = [
  ['plain HTTP', 'http://x7.example.net/a'],
  ['another port', 'https://x7.example.net:8443/a'],
  ['user info', 'https://user@x7.example.net/a'],
  ['an IPv4 address', 'https://93.184.216.34/a'],
  ['an IPv6 address', 'https://[2606:4700:4700::1111]/a'],
  ['a decimal IPv4 address', 'https://2130706433/a'],
  ['a hexadecimal IPv4 address', 'https://0x7f000001/a'],
  ['an octal IPv4 address', 'https://0177.0.0.1/a'],
  ['localhost', 'https://localhost/a'],
  ['a single label', 'https://printer/a'],
  ['a .local name', 'https://nas.local/a'],
  ['a home network name', 'https://nas.home.arpa/a'],
  ['a .test name', 'https://mock-store.golpo.test/a'],
];

describe('the network permission *', () => {
  it('needs API 1.3, and the message says so', () => {
    const check = (minor: bigint) => validateAllowlist(['*'], undefined, undefined, { major: 1n, minor });
    expect(check(3n)).toEqual([]);
    expect(check(2n)[0]?.detail).toBe('"*" (any public website) needs apiVersion 1.3 or later');
  });

  it('is refused by parse unless it is asked for', () => {
    expect(() => DomainAllowlist.parse(['*'])).toThrow();
    expect(DomainAllowlist.parse(['*'], true).patterns).toEqual(['*']);
  });

  it('the mock host applies it by the declared API version', () => {
    const manifest = (apiVersion: string) => ({ apiVersion, capabilities: ['search'], permissions: { network: ['*'] } });
    expect(new MockHost({ manifest: manifest('1.3') }).members).toContain('fetch');
    expect(() => new MockHost({ manifest: manifest('1.2') })).toThrow(/may use \*/);
  });

  it('answers a host nobody listed from a fixture, also after a redirect', async () => {
    const m = mock([redirect('https://x7.example.net/a'), answer('https://x7.example.net/a')]);
    const r = await m.fetch([START, { headers: { Authorization: 'Bearer s', Cookie: 'c=1' } }]);
    expect(r['body']).toBe('hello');
    expect(m.requests[0]?.headers).toMatchObject({ authorization: 'Bearer s', cookie: 'c=1' });
    expect(m.requests[1]?.headers).not.toHaveProperty('authorization');
    expect(m.requests[1]?.headers).not.toHaveProperty('cookie');
  });

  it('never reaches the network for a request no fixture answers', async () => {
    const m = mock([]);
    await expect(m.fetch(['https://x7.example.net/other'])).rejects.toBeDefined();
    expect(m.unmatched).toHaveLength(1);
    expect(() => m.assertNoUnmatched()).toThrow(/x7\.example\.net\/other/);
  });

  for (const [what, url] of REFUSED) {
    it(`refuses ${what} on the first request, after a redirect and in plugin output`, async () => {
      expect(await reasonOf(mock([]).fetch([url]))).toBe(url.startsWith('http:') ? 'insecure-scheme' : 'domain-not-allowed');
      const m = mock([redirect(url)]);
      expect(await reasonOf(m.fetch([START]))).toBe('domain-not-allowed');
      expect(m.requests).toHaveLength(1);
      expect(checkContractUrl(url, DomainAllowlist.parse(['*'], true)).url).toBeUndefined();
    });
  }

  it('follows at most 5 redirects', async () => {
    const hop = (i: number): string => `https://h${i}.example.net/a`;
    const chain = Array.from({ length: 6 }, (_, i) => redirect(hop(i + 1), i === 0 ? START : hop(i)));
    const m = mock([...chain, answer(hop(6))]);
    expect(await reasonOf(m.fetch([START]))).toBe('too-many-redirects');
    expect(m.requests).toHaveLength(6);
  });

  it('record mode refuses a name with any address that is not public', async () => {
    for (const address of ['127.0.0.1', '10.0.0.1', '169.254.169.254', '100.64.0.1', '224.0.0.1', '0.0.0.0', '::1', '::ffff:10.0.0.1']) {
      const transport = vettedTransport({
        resolve: () =>
          Promise.resolve([
            { address: '93.184.216.34', family: 4 },
            { address, family: address.includes(':') ? 6 : 4 },
          ]),
      });
      const m = new MockFetch({ allowlist: ['*'], fixtures: [], live: transport });
      expect(await reasonOf(m.fetch(['https://nas.example.net/a'])), address).toBe('address-not-allowed');
    }
  });
});
