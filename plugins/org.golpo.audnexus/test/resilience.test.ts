// The cache, the requests per minute, the wait after a 429 and the error codes (MET-401).
import { describe, expect, it } from 'vitest';
import { answer, book, session, thrown, url } from './support.js';

const HOUR = 3_600_000;
const found = (title: string, n = 1) => answer(url(`${title} Test Author`), 200, { json: [book(n, { title })] });

describe('the cache', () => {
  it('answers the same lookup for 24 hours without a request, then asks again', async () => {
    const s = await session(found('A'));
    const first = await s.byTitle('A');
    s.clock.advance(24 * HOUR - 1);
    expect(await s.byTitle('A')).toEqual(first);
    expect(s.urls()).toHaveLength(1);
    s.clock.advance(1);
    await s.byTitle('A');
    expect(s.urls()).toHaveLength(2);
  });

  it('keeps an empty answer too', async () => {
    const s = await session();
    for (let i = 0; i < 2; i += 1) expect(await s.lookup({ title: 'zzzqx nosuchbook', authors: ['Nobody Atall'] })).toEqual([]);
    expect(s.urls()).toHaveLength(2);
  });

  it('is kept apart by region and does not serve an entry from the future', async () => {
    const s = await session([...found('A'), ...answer(url('A Test Author', 'uk'), 200, { json: [] }), ...answer(url('A', 'uk'), 200, { json: [] })]);
    await s.byTitle('A');
    s.host.settings.setValue('region', 'uk');
    expect(await s.byTitle('A')).toEqual([]);
    s.host.settings.setValue('region', 'us');
    s.clock.set(Date.UTC(2025, 0, 1));
    await s.byTitle('A');
    expect(s.urls()).toHaveLength(4);
  });

  it('holds no ratings, ids of people or further authors of the query', async () => {
    const s = await session(answer(url('A Test Author'), 200, { json: [book(1, { rating: '4.9', authors: [{ asin: 'B00G0WYW92', name: 'Test Author' }] })] }));
    await s.lookup({ title: 'A', authors: ['Test Author', 'Second Author'], isbn: '9781405607797' });
    let all = '';
    for (const k of (await s.host.storage.keys()) as string[]) all += k + JSON.stringify(await s.host.storage.get(k));
    expect(all).toContain('Test Reader');
    expect(all).not.toMatch(/4\.9|B00G0WYW92|Second Author|9781405607797/);
  });

  it('stays within the storage quota with large answers', async () => {
    const summary = 'long text '.repeat(500);
    const titles = Array.from({ length: 45 }, (_, i) => `b${i}`);
    const s = await session(titles.flatMap((t) => answer(url(`${t} Test Author`), 200, { json: Array.from({ length: 10 }, (_, i) => book(i, { summary })) })));
    for (const t of titles) await s.byTitle(t);
    let bytes = 0;
    for (const k of (await s.host.storage.keys()) as string[]) bytes += JSON.stringify(await s.host.storage.get(k)).length;
    expect(bytes).toBeGreaterThan(500 * 1024);
    expect(bytes).toBeLessThan(1024 * 1024);
    await s.byTitle('b44');
    expect(s.urls()).toHaveLength(45); // the newest is kept
    await s.byTitle('b0');
    expect(s.urls()).toHaveLength(46); // the oldest made room
  });
});

describe('60 requests a minute', () => {
  it('sends no 61st request within a minute and says how long to wait', async () => {
    const titles = Array.from({ length: 61 }, (_, i) => `t${i}`);
    const s = await session(titles.flatMap((t, i) => found(t, i)));
    for (const t of titles.slice(0, 60)) {
      await s.byTitle(t);
      s.clock.advance(500);
    }
    expect(await thrown(s.byTitle('t60'))).toMatchObject({ code: 'rate-limited', retryAfterSeconds: 30 });
    expect(s.urls()).toHaveLength(60);
    expect(await s.byTitle('t0')).toHaveLength(1); // the cache still answers
    s.clock.advance(30_000);
    expect(await s.byTitle('t60')).toHaveLength(1);
    expect(s.urls()).toHaveLength(61);
  });
});

describe('a 429', () => {
  const busy = (headers: Record<string, string>) => answer(url('Slow Test Author'), 429, 'busy', headers);

  it('stops every request until the time is over, but not the cache', async () => {
    const s = await session([...found('A'), ...found('B', 2), ...busy({ 'retry-after': '42' })]);
    await s.byTitle('A');
    expect(await thrown(s.byTitle('Slow'))).toMatchObject({ code: 'rate-limited', retryAfterSeconds: 42 });
    s.clock.advance(2_000);
    expect(await thrown(s.byTitle('B'))).toMatchObject({ code: 'rate-limited', retryAfterSeconds: 40 });
    expect(await s.byTitle('A')).toHaveLength(1);
    expect(s.urls()).toHaveLength(2);
    s.clock.advance(40_000);
    expect(await s.byTitle('B')).toHaveLength(1);
  });

  it.each([
    [{ 'retry-after': 'Thu, 01 Jan 2026 00:02:00 GMT' }, 120],
    [{ 'x-ratelimit-reset': '17' }, 17],
    [{ 'retry-after': 'soon' }, 60],
    [{ 'retry-after': '999999' }, 3600],
    [{}, 60],
  ])('reads %j as %i seconds', async (headers, seconds) => {
    const s = await session(busy(headers as Record<string, string>));
    expect(await thrown(s.byTitle('Slow'))).toMatchObject({ code: 'rate-limited', retryAfterSeconds: seconds });
  });

  it('does not wait for years when the clock went back', async () => {
    const s = await session([...found('A'), ...busy({})]);
    await thrown(s.byTitle('Slow'));
    s.clock.set(Date.UTC(2020, 0, 1));
    expect(await s.byTitle('A')).toHaveLength(1);
  });
});

describe('other failures', () => {
  it.each([400, 403, 404, 500, 503])('maps %i to network', async (status) => {
    const s = await session(answer(url('Bad Test Author'), status, { json: { error: 'x' } }));
    const error = await thrown(s.byTitle('Bad'));
    expect(error).toMatchObject({ code: 'network' });
    expect(error.message).toContain(String(status));
    await thrown(s.byTitle('Bad'));
    expect(s.urls()).toHaveLength(2); // not cached
  });

  it.each(['<html>oops</html>', '{"books":[]}', '[{', 'null'])('maps the body %s to network', async (body) => {
    const s = await session(answer(url('Odd Test Author'), 200, body));
    expect(await thrown(s.byTitle('Odd'))).toMatchObject({ code: 'network' });
    await thrown(s.byTitle('Odd'));
    expect(s.urls()).toHaveLength(2);
  });

  it('passes on that the device is offline', async () => {
    expect(await thrown((await session()).byTitle('Synthetic Offline'))).toMatchObject({ code: 'network', reason: 'offline' });
  });
});
