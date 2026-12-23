// Unit tests for the fake range server. They start it in-process on an ephemeral loopback port and talk to it
// with node:http / fetch: no podman, no network beyond 127.0.0.1. Run: node --test tools/fake-range-server/test/
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { request } from 'node:http';
import { after, before, beforeEach, describe, it } from 'node:test';
import { byteAt, sha256Of, slice } from '../src/content.mjs';
import { parseRange } from '../src/range.mjs';
import { startFakeRangeServer } from '../src/server.mjs';
import { budgetOf } from '../../../packages/plugin_sdk/test/support/performance-budget.mjs';

let fake;
const url = (path) => `${fake.url}${path}`;
const post = (path) => fetch(url(path), { method: 'POST' }).then((r) => r.json());

before(async () => {
  fake = await startFakeRangeServer();
});
after(() => {
  fake.server.closeAllConnections();
  fake.server.close();
});
beforeEach(() => post('/_control/reset'));

// Reads a response without following redirects and without throwing when the body is cut short.
function raw(path, headers = {}, method = 'GET') {
  return new Promise((resolve) => {
    const req = request(url(path), { method, headers }, (res) => {
      const chunks = [];
      let ended = false;
      res.on('data', (c) => chunks.push(c));
      res.on('end', () => (ended = true));
      res.on('close', () => resolve({ status: res.statusCode, headers: res.headers, body: Buffer.concat(chunks), ended, aborted: res.aborted }));
      res.on('error', () => {});
    });
    req.on('error', () => {});
    req.end();
  });
}

describe('content and range parsing', () => {
  it('produces the same bytes for any slice', () => {
    assert.deepEqual(slice(100, 140), Buffer.concat([slice(100, 120), slice(120, 140)]));
    assert.equal(slice(5, 6)[0], byteAt(5));
    assert.notEqual(sha256Of(1000, 0), sha256Of(1000, 1));
  });

  it('parses single ranges', () => {
    assert.deepEqual(parseRange('bytes=0-9', 100), { kind: 'range', start: 0, end: 9 });
    assert.deepEqual(parseRange('bytes=90-', 100), { kind: 'range', start: 90, end: 99 });
    assert.deepEqual(parseRange('bytes=-10', 100), { kind: 'range', start: 90, end: 99 });
    assert.deepEqual(parseRange('bytes=50-500', 100), { kind: 'range', start: 50, end: 99 });
  });

  it('flags unsatisfiable and ignores unusable headers', () => {
    assert.deepEqual(parseRange('bytes=100-', 100), { kind: 'unsatisfiable' });
    assert.deepEqual(parseRange('bytes=9-3', 100), { kind: 'unsatisfiable' });
    assert.deepEqual(parseRange('bytes=-0', 100), { kind: 'unsatisfiable' });
    assert.deepEqual(parseRange(undefined, 100), { kind: 'none' });
    assert.deepEqual(parseRange('items=0-1', 100), { kind: 'none' });
    assert.deepEqual(parseRange('bytes=0-1,5-6', 100), { kind: 'none' });
    assert.deepEqual(parseRange('bytes=-', 100), { kind: 'none' });
  });
});

describe('binding and health', () => {
  it('binds to loopback by default', () => {
    assert.equal(fake.server.address().address, '127.0.0.1');
    assert.equal(fake.host, '127.0.0.1');
  });

  it('answers /healthz and 404s unknown paths', async () => {
    assert.deepEqual(await (await fetch(url('/healthz'))).json(), { status: 'ok' });
    assert.equal((await fetch(url('/nothing'))).status, 404);
    assert.equal((await fetch(url('/files/a.bin'), { method: 'POST' })).status, 405);
  });
});

describe('plain and range requests', () => {
  it('serves the whole file with validators and Accept-Ranges', async () => {
    const res = await fetch(url('/files/a.bin?size=1000&seed=3'));
    assert.equal(res.status, 200);
    assert.equal(res.headers.get('accept-ranges'), 'bytes');
    assert.equal(res.headers.get('content-length'), '1000');
    assert.ok(res.headers.get('etag')?.startsWith('"'));
    assert.ok(res.headers.get('last-modified'));
    assert.deepEqual(Buffer.from(await res.arrayBuffer()), slice(0, 1000, 3));
  });

  it('answers a single range with 206 and Content-Range', async () => {
    const res = await fetch(url('/files/a.bin?size=1000'), { headers: { Range: 'bytes=100-199' } });
    assert.equal(res.status, 206);
    assert.equal(res.headers.get('content-range'), 'bytes 100-199/1000');
    assert.equal(res.headers.get('content-length'), '100');
    assert.deepEqual(Buffer.from(await res.arrayBuffer()), slice(100, 200));
  });

  it('answers open-ended and suffix ranges', async () => {
    const open = await fetch(url('/files/a.bin?size=1000'), { headers: { Range: 'bytes=990-' } });
    assert.equal(open.headers.get('content-range'), 'bytes 990-999/1000');
    const suffix = await fetch(url('/files/a.bin?size=1000'), { headers: { Range: 'bytes=-5' } });
    assert.equal(suffix.headers.get('content-range'), 'bytes 995-999/1000');
  });

  it('answers 416 with the size for an unsatisfiable range', async () => {
    const res = await fetch(url('/files/a.bin?size=1000'), { headers: { Range: 'bytes=1000-' } });
    assert.equal(res.status, 416);
    assert.equal(res.headers.get('content-range'), 'bytes */1000');
  });

  it('answers HEAD without a body', async () => {
    const res = await raw('/files/a.bin?size=1000', {}, 'HEAD');
    assert.equal(res.status, 200);
    assert.equal(res.headers['content-length'], '1000');
    assert.equal(res.body.length, 0);
  });

  it('serves an empty file', async () => {
    const res = await fetch(url('/files/a.bin?size=0'));
    assert.equal(res.status, 200);
    assert.equal((await res.arrayBuffer()).byteLength, 0);
  });

  it('rejects a bad size', async () => {
    assert.equal((await fetch(url('/files/a.bin?size=abc'))).status, 400);
    assert.equal((await fetch(url('/files/a.bin?size=-1'))).status, 400);
  });
});

describe('validators and If-Range', () => {
  it('honours If-Range with the current ETag and with Last-Modified', async () => {
    const first = await fetch(url('/files/v.bin?size=500'));
    const etag = first.headers.get('etag');
    const modified = first.headers.get('last-modified');
    await first.arrayBuffer();
    const byEtag = await fetch(url('/files/v.bin?size=500'), { headers: { Range: 'bytes=100-', 'If-Range': etag } });
    assert.equal(byEtag.status, 206);
    await byEtag.arrayBuffer();
    const byDate = await fetch(url('/files/v.bin?size=500'), { headers: { Range: 'bytes=100-', 'If-Range': modified } });
    assert.equal(byDate.status, 206);
    await byDate.arrayBuffer();
  });

  it('answers 200 with the whole file when the If-Range validator is stale', async () => {
    const stale = await fetch(url('/files/v.bin?size=500'), { headers: { Range: 'bytes=100-', 'If-Range': '"old"' } });
    assert.equal(stale.status, 200);
    assert.equal((await stale.arrayBuffer()).byteLength, 500);
  });

  it('changes the validators on demand, for one path or all', async () => {
    const before = await fetch(url('/files/v.bin?size=500'));
    const etag = before.headers.get('etag');
    const modified = before.headers.get('last-modified');
    await before.arrayBuffer();
    assert.deepEqual(await post('/_control/bump?path=/files/v.bin'), { path: '/files/v.bin', generation: 1 });
    const after = await fetch(url('/files/v.bin?size=500'), { headers: { Range: 'bytes=10-', 'If-Range': etag } });
    assert.equal(after.status, 200, 'the old ETag no longer matches');
    assert.notEqual(after.headers.get('etag'), etag);
    assert.notEqual(after.headers.get('last-modified'), modified);
    await after.arrayBuffer();
    const other = await fetch(url('/files/w.bin?size=500'));
    assert.match(other.headers.get('etag'), /-g0"$/);
    await other.arrayBuffer();
    await post('/_control/bump');
    const all = await fetch(url('/files/w.bin?size=500'));
    assert.match(all.headers.get('etag'), /-g1"$/);
    await all.arrayBuffer();
  });

  it('can offer only one validator, a fixed ETag, or none', async () => {
    const etagOnly = await fetch(url('/files/v.bin?size=5&validators=etag&etag=%22fixed%22'));
    assert.equal(etagOnly.headers.get('etag'), '"fixed"');
    assert.equal(etagOnly.headers.get('last-modified'), null);
    await etagOnly.arrayBuffer();
    const dateOnly = await fetch(url('/files/v.bin?size=5&validators=last-modified'));
    assert.equal(dateOnly.headers.get('etag'), null);
    assert.ok(dateOnly.headers.get('last-modified'));
    await dateOnly.arrayBuffer();
    const none = await fetch(url('/files/v.bin?size=5&validators=none'));
    assert.equal(none.headers.get('etag'), null);
    assert.equal(none.headers.get('last-modified'), null);
    await none.arrayBuffer();
  });
});

describe('fault injection', () => {
  it('sends a chunked body without a Content-Length', async () => {
    const chunked = await raw('/files/a.bin?size=100000&chunked=1');
    assert.equal(chunked.headers['content-length'], undefined);
    assert.equal(chunked.headers['transfer-encoding'], 'chunked');
    assert.equal(chunked.body.length, 100000);
  });

  it('drops the connection after N bytes of the body', async () => {
    const res = await raw('/files/a.bin?size=100000&dropAfter=30000');
    assert.equal(res.headers['content-length'], '100000');
    assert.equal(res.body.length, 30000);
    assert.deepEqual(res.body, slice(0, 30000));
    assert.equal(res.ended, false, 'the body was cut short');
  });

  it('drops a ranged response too, counted from the range start', async () => {
    const res = await raw('/files/a.bin?size=100000&dropAfter=1000', { Range: 'bytes=60000-' });
    assert.equal(res.status, 206);
    assert.deepEqual(res.body, slice(60000, 61000));
  });

  it('applies a fault to the first `times` requests only', async () => {
    const path = '/files/a.bin?size=100000&dropAfter=10&times=1';
    const first = await raw(path);
    const second = await raw(path);
    assert.equal(first.body.length, 10);
    assert.equal(second.body.length, 100000);
    assert.equal(second.ended, true);
  });

  it('answers a chosen error status', async () => {
    const res = await fetch(url('/files/a.bin?status=503'));
    assert.equal(res.status, 503);
    await res.text();
    const fine = await fetch(url('/files/a.bin?size=10&status=503&times=0'));
    assert.equal(fine.status, 200);
    await fine.arrayBuffer();
  });

  it('answers 429 with Retry-After', async () => {
    const res = await fetch(url('/files/a.bin?status=429&retryAfter=7'));
    assert.equal(res.status, 429);
    assert.equal(res.headers.get('retry-after'), '7');
    await res.text();
  });

  it('can declare a wrong Content-Length, longer or shorter than the body', async () => {
    const longer = await raw('/files/a.bin?size=1000&wrongLength=50');
    assert.equal(longer.headers['content-length'], '1050');
    assert.equal(longer.body.length, 1000);
    assert.equal(longer.ended, false, 'fewer bytes than declared');
    const shorter = await raw('/files/a.bin?size=1000&wrongLength=-50');
    assert.equal(shorter.headers['content-length'], '950');
  });

  it('can ignore Range and answer 200 with the whole body', async () => {
    const res = await fetch(url('/files/a.bin?size=1000&ignoreRange=1'), { headers: { Range: 'bytes=500-' } });
    assert.equal(res.status, 200);
    assert.equal(res.headers.get('content-range'), null);
    assert.equal((await res.arrayBuffer()).byteLength, 1000);
  });

  it('redirects, with a chosen status', async () => {
    const res = await fetch(url('/files/a.bin?redirect=https%3A%2F%2Fother.example%2Fb.bin&redirectStatus=307'), { redirect: 'manual' });
    assert.equal(res.status, 307);
    assert.equal(res.headers.get('location'), 'https://other.example/b.bin');
    const bad = await fetch(url('/files/a.bin?redirect=%2Fx&redirectStatus=200'));
    assert.equal(bad.status, 400);
  });

  it('can bounce through several redirects before serving', async () => {
    const res = await fetch(url('/files/a.bin?size=10&hops=3'));
    assert.equal(res.status, 200);
    assert.equal((await res.arrayBuffer()).byteLength, 10);
    const log = await (await fetch(url('/_control/requests'))).json();
    assert.deepEqual(
      log.map((e) => e.status),
      [302, 302, 302, 200],
    );
  });
});

describe('throttling', () => {
  it('limits the transfer to about the requested bytes per second', async () => {
    const started = Date.now();
    const res = await fetch(url('/files/a.bin?size=3000&throttle=10000'));
    const body = Buffer.from(await res.arrayBuffer());
    const elapsed = Date.now() - started;
    assert.equal(body.length, 3000);
    // 3000 bytes at 10000 B/s is three 1000-byte ticks of 100 ms: two waits. Allow scheduling slack.
    assert.ok(elapsed >= 180, `finished too fast: ${elapsed} ms`);
    assert.ok(elapsed < budgetOf(3000), `finished too slowly: ${elapsed} ms`);
  });
});

describe('control endpoint', () => {
  it('logs requests with their range, If-Range and Authorization headers', async () => {
    const res = await fetch(url('/files/a.bin?size=1000'), {
      headers: { Range: 'bytes=60-', 'If-Range': '"x"', Authorization: 'Bearer t' },
    });
    await res.arrayBuffer();
    const log = await (await fetch(url('/_control/requests'))).json();
    assert.equal(log.length, 1);
    assert.deepEqual(
      { range: log[0].range, ifRange: log[0].ifRange, authorization: log[0].authorization, status: log[0].status },
      { range: 'bytes=60-', ifRange: '"x"', authorization: 'Bearer t', status: 200 },
    );
    const state = await (await fetch(url('/_control/state'))).json();
    assert.equal(state.requests, 1);
  });

  it('reset clears counters, generations and the log', async () => {
    await post('/_control/bump');
    await (await fetch(url('/files/a.bin?size=1'))).arrayBuffer();
    await post('/_control/reset');
    const state = await (await fetch(url('/_control/state'))).json();
    assert.deepEqual(state, { requests: 0, generations: {}, hits: {} });
  });

  it('computes the SHA-256 of a virtual file', async () => {
    const body = await (await fetch(url('/_control/sha256?size=5000&seed=2'))).json();
    assert.equal(body.sha256, createHash('sha256').update(slice(0, 5000, 2)).digest('hex'));
  });

  it('404s an unknown action', async () => {
    assert.equal((await fetch(url('/_control/nope'))).status, 404);
  });
});
