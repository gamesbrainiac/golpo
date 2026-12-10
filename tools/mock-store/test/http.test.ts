import { describe, expect, it } from 'vitest';
import { configFromEnv } from '../src/config.ts';
import { readJsonObject } from '../src/http/json.ts';
import { sendJson } from '../src/http/json.ts';
import type { RouteModule } from '../src/service.ts';
import { TOKEN, start } from './helpers.ts';

const echo: RouteModule = ({ config }) => [
  {
    method: 'POST',
    path: '/test/echo/:name',
    handler: async ({ req, res, params }) => {
      const body = await readJsonObject(req, config.maxBodyBytes);
      sendJson(res, 200, { name: params['name'], body });
    },
  },
  {
    method: 'GET',
    path: '/test/boom',
    handler: () => {
      throw new Error('secret internal detail');
    },
  },
];

describe('control token', () => {
  it('disables the admin interface when no token is configured', async () => {
    const { url } = await start();
    const res = await fetch(`${url}/admin/reset`, { method: 'POST', headers: { 'x-control-token': 'anything' } });
    expect(res.status).toBe(403);
    expect(((await res.json()) as { error: string }).error).toBe('admin-disabled');
  });

  it('answers 401 without or with a wrong token and leaves state alone', async () => {
    const { app, url } = await start({ controlToken: TOKEN });
    const reader = app.service.store.state.accounts[0];
    if (!reader) throw new Error('no seeded account');
    reader.credits = 0;
    for (const headers of [{}, { 'x-control-token': 'wrong' }, { 'x-control-token': `${TOKEN}x` }, { 'x-control-token': '' }]) {
      const res = await fetch(`${url}/admin/reset`, { method: 'POST', headers });
      expect(res.status).toBe(401);
      expect(((await res.json()) as { error: string }).error).toBe('unauthorized');
    }
    expect(reader.credits).toBe(0);
  });
});

describe('routing', () => {
  it('answers unknown paths with 404 and the standard error body', async () => {
    const { url } = await start();
    const res = await fetch(`${url}/nope`);
    expect(res.status).toBe(404);
    expect(res.headers.get('content-type')).toMatch(/application\/json/);
    expect(await res.json()).toEqual({ error: 'not-found', message: 'no such endpoint' });
  });

  it('answers a wrong method with 405 and an Allow header', async () => {
    const { url } = await start();
    const res = await fetch(`${url}/healthz`, { method: 'POST' });
    expect(res.status).toBe(405);
    expect(res.headers.get('allow')).toBe('GET');
    expect(((await res.json()) as { error: string }).error).toBe('method-not-allowed');
    expect((await fetch(`${url}/admin/reset`)).status).toBe(405);
  });

  it('answers 500 without leaking internals', async () => {
    const { url } = await start({ extraModules: [echo] });
    const res = await fetch(`${url}/test/boom`);
    expect(res.status).toBe(500);
    expect(await res.text()).not.toContain('secret internal detail');
  });
});

describe('JSON body handling', () => {
  const post = (url: string, body: string, type = 'application/json') =>
    fetch(`${url}/test/echo/a%20b`, { method: 'POST', headers: { 'content-type': type }, body });

  it('parses an object body and path parameters', async () => {
    const { url } = await start({ extraModules: [echo] });
    const res = await post(url, '{"x":1}');
    expect(await res.json()).toEqual({ name: 'a b', body: { x: 1 } });
  });

  it('rejects malformed JSON, non-objects and the wrong media type', async () => {
    const { url } = await start({ extraModules: [echo] });
    expect((await post(url, '{nope')).status).toBe(400);
    expect((await post(url, '[1]')).status).toBe(400);
    const wrong = await post(url, '{}', 'text/plain');
    expect(wrong.status).toBe(415);
  });

  it('refuses a body over the size limit with 413', async () => {
    const { url } = await start({ extraModules: [echo], maxBodyBytes: 64 });
    const big = JSON.stringify({ pad: 'x'.repeat(200) });
    const res = await post(url, big);
    expect(res.status).toBe(413);
    expect(((await res.json()) as { error: string }).error).toBe('payload-too-large');
    expect((await post(url, '{"ok":true}')).status).toBe(200);
  });
});

describe('configuration and logging', () => {
  it('binds to loopback by default', async () => {
    expect(configFromEnv({}).host).toBe('127.0.0.1');
    expect(configFromEnv({}).controlToken).toBeNull();
    const { app } = await start();
    const address = app.server.address();
    expect(typeof address === 'object' && address?.address).toBe('127.0.0.1');
  });

  it('reads the environment and rejects a bad port', () => {
    const c = configFromEnv({ MOCK_STORE_HOST: '0.0.0.0', MOCK_STORE_PORT: '9000', MOCK_STORE_CONTROL_TOKEN: 't' });
    expect([c.host, c.port, c.controlToken]).toEqual(['0.0.0.0', 9000, 't']);
    expect(() => configFromEnv({ MOCK_STORE_PORT: 'abc' })).toThrow(/MOCK_STORE_PORT/);
  });

  it('logs method, path and status but never queries or headers', async () => {
    const lines: string[] = [];
    const { url } = await start({ log: (l) => lines.push(l), controlToken: TOKEN });
    await fetch(`${url}/healthz?token=SECRETQUERY`, { headers: { authorization: 'Bearer SECRETBEARER', 'x-control-token': TOKEN } });
    expect(lines).toHaveLength(1);
    expect(lines[0]).toMatch(/^GET \/healthz 200 \d+ms$/);
    expect(lines.join('\n')).not.toMatch(/SECRET/);
  });

  it('shuts down gracefully', async () => {
    const { app, url } = await start();
    await fetch(`${url}/healthz`);
    await app.close();
    await expect(fetch(`${url}/healthz`)).rejects.toThrow();
    await app.close();
  });
});
