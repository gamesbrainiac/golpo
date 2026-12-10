import { describe, expect, it } from 'vitest';
import { start } from './helpers.ts';

describe('GET /healthz', () => {
  it('answers ok without touching state', async () => {
    const { app, url } = await start();
    const before = JSON.stringify(app.service.store.state);
    const res = await fetch(`${url}/healthz`);
    expect(res.status).toBe(200);
    expect(await res.json()).toEqual({ status: 'ok' });
    expect(JSON.stringify(app.service.store.state)).toBe(before);
  });
});

describe('GET /about', () => {
  it('names a Golpo test fixture with its own scheme and the no-third-party-DRM statement', async () => {
    const { url } = await start();
    const res = await fetch(`${url}/about`);
    expect(res.status).toBe(200);
    const body = (await res.json()) as Record<string, string>;
    expect(body['name']).toBe('Golpo mock store');
    expect(body['description']).toMatch(/Golpo test fixture/);
    expect(body['version']).toMatch(/^\d+\.\d+\.\d+$/);
    expect(body['scheme']).toBe('golpo-mock-aes');
    expect(body['schemeStatement']).toContain("Golpo's own test scheme");
    expect(body['statement']).toBe(
      'This service implements no third-party DRM and cannot be used to decrypt any third-party content. It is not Audible or any other store.',
    );
  });
});
