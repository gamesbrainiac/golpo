import { describe, expect, it } from 'vitest';
import { createApp } from '../src/app.ts';
import { loadSeed } from '../src/state/seed.ts';
import { Store, freshState } from '../src/state/store.ts';
import { TOKEN, start } from './helpers.ts';
import { join } from 'node:path';
import { packageDir } from '../src/config.ts';

const seed = loadSeed(join(packageDir, 'seed'));

describe('seed', () => {
  it('has the accounts the BDD support expects', () => {
    expect(seed.users.map((u) => [u.username, u.credits])).toEqual([
      ['reader', 3],
      ['empty', 0],
      ['other', 3],
    ]);
    expect(seed.marketplaces).toEqual(['us', 'uk', 'de']);
    expect(seed.clients[0]?.redirectUris).toEqual([
      'golpo-plugin://callback/org.golpo.mockstore',
      'golpo-open-plugin://callback/org.golpo.mockstore',
    ]);
  });
});

describe('reset', () => {
  it('restores the seed state exactly, as a function', () => {
    const store = new Store(seed);
    const fresh = freshState(seed);
    expect(store.state).toEqual(fresh);
    const account = store.state.accounts[0];
    if (!account) throw new Error('no seeded account');
    account.credits = 0;
    store.state.settings.downloadUrlTtlSeconds = 1;
    store.state.accounts.pop();
    expect(store.state).not.toEqual(fresh);
    store.reset();
    expect(store.state).toEqual(fresh);
  });

  it('shares no references between resets or with the seed', () => {
    const store = new Store(seed);
    const first = store.state;
    store.reset();
    const second = store.state;
    expect(second).not.toBe(first);
    expect(second.accounts[0]).not.toBe(first.accounts[0]);
    expect(second.clients[0]?.redirectUris).not.toBe(first.clients[0]?.redirectUris);
    const reader = second.accounts[0];
    if (!reader) throw new Error('no seeded account');
    reader.credits = 99;
    (second.clients[0]?.redirectUris as string[]).push('x://y');
    store.reset();
    expect(store.state.accounts[0]?.credits).toBe(3);
    expect(store.state.clients[0]?.redirectUris).toHaveLength(2);
    expect(seed.users[0]?.credits).toBe(3);
    expect(Object.isFrozen(seed.users[0])).toBe(true);
  });

  it('is exposed in-process by the app', () => {
    const app = createApp({ port: 0 });
    const reader = app.service.store.state.accounts[0];
    if (!reader) throw new Error('no seeded account');
    reader.credits = 0;
    app.reset();
    expect(app.service.store.state.accounts[0]?.credits).toBe(3);
  });

  it('is exposed over HTTP with the control token', async () => {
    const { app, url } = await start({ controlToken: TOKEN });
    const reader = app.service.store.state.accounts[0];
    if (!reader) throw new Error('no seeded account');
    reader.credits = 0;
    const res = await fetch(`${url}/admin/reset`, { method: 'POST', headers: { 'x-control-token': TOKEN } });
    expect(res.status).toBe(200);
    expect(await res.json()).toEqual({ status: 'reset' });
    expect(app.service.store.state).toEqual(freshState(seed));
  });
});
