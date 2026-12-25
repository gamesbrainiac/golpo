// The scrub rules of design D12 on the debrid fixtures (DBR-402): no live request, no file reads
// outside fixtures/debrid. The planted-value tests prove the check fails; they write temp copies and
// never commit a bad fixture.
import { cpSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, describe, expect, it } from 'vitest';
import { loadFixtureDir, parseFixtureFile } from '@golpoaudio/plugin-sdk';
import { checkFixtureDir, scrubProblems } from './support/fixture-scrub.mjs';

const DEBRID = resolve(dirname(fileURLToPath(import.meta.url)), '../fixtures/debrid');
const PLANTED_TOKEN = 'abcdefghijklmnopqrstuvwxyz0123456789'; // 36 characters
const temps: string[] = [];
afterEach(() => {
  for (const d of temps.splice(0)) rmSync(d, { recursive: true, force: true });
});

function copyWith(extraName: string, extraText: string): string {
  const dir = mkdtempSync(join(tmpdir(), 'debrid-scrub-'));
  temps.push(dir);
  cpSync(DEBRID, dir, { recursive: true });
  writeFileSync(join(dir, extraName), extraText);
  return dir;
}

const withUrl = (url: string) => JSON.stringify({ format: 1, fixtures: [{ request: { method: 'GET', url: 'https://api.torbox.app/v1/api/user/me' }, response: { status: 200, body: { json: { data: url } } } }] });

describe('the debrid fixtures are scrubbed (design D12)', () => {
  it('pass every rule', () => {
    expect(checkFixtureDir(DEBRID)).toEqual([]);
  });

  it('all parse with the SDK loader and cover both providers', () => {
    const files = readdirSync(DEBRID).filter((f) => f.endsWith('.json'));
    let total = 0;
    for (const f of files) total += parseFixtureFile(readFileSync(join(DEBRID, f), 'utf8'), f).length;
    expect(loadFixtureDir(DEBRID)).toHaveLength(total);
    for (const prefix of ['torbox', 'premiumize']) {
      for (const part of ['account', 'cache-miss', 'cache-hit', 'add', 'status-running', 'status-copying', 'add-quota', 'add-rate-limited', 'server-error']) {
        if (prefix === 'premiumize' && part === 'status-copying') continue;
        expect(files.some((f) => f.startsWith(`${prefix}-`) && f.includes(part)), `${prefix} ${part}`).toBe(true);
      }
    }
  });

  it('every TorBox link carries token=TEST-KEY and every key is the placeholder', () => {
    const all = readdirSync(DEBRID).filter((f) => f.endsWith('.json')).map((f) => readFileSync(join(DEBRID, f), 'utf8')).join('\n');
    expect(all).toContain('token=TEST-KEY');
    for (const m of all.matchAll(/https:\/\/[^"]*tb-cdn\.st[^"]*/g)) expect(m[0]).toMatch(/\?token=TEST-KEY$/);
    for (const m of all.matchAll(/Bearer [^"]*/g)) expect(m[0]).toBe('Bearer TEST-KEY');
  });

  it('fails on a planted 36-character token and names the file', () => {
    const dir = copyWith('planted-token.json', withUrl(`https://nexus-1.weur.tb-cdn.st/dl/x/f.mp3?token=${PLANTED_TOKEN}`));
    const problems = checkFixtureDir(dir);
    expect(problems.length).toBeGreaterThan(0);
    expect(problems.every((p: { file: string }) => p.file === 'planted-token.json')).toBe(true);
    expect(problems.map((p: { rule: string }) => p.rule)).toEqual(expect.arrayContaining(['token', 'token-run']));
    expect(JSON.stringify(problems)).not.toContain(PLANTED_TOKEN);
  });

  it('fails on a planted email address', () => {
    const dir = copyWith('planted-email.json', withUrl('contact test.person@example.org'));
    expect(checkFixtureDir(dir)).toEqual([expect.objectContaining({ file: 'planted-email.json', rule: 'email' })]);
  });

  it('fails on a Bearer or apikey value other than the placeholder', () => {
    expect(scrubProblems(withUrl('Bearer realvalue123')).map((p: { rule: string }) => p.rule)).toContain('bearer');
    expect(scrubProblems(withUrl('https://www.premiumize.me/api/x?apikey=realvalue123')).map((p: { rule: string }) => p.rule)).toContain('apikey');
  });

  it('fails on customer_id, email and auth_id fields with a value, and allows empty ones', () => {
    for (const name of ['customer_id', 'email', 'auth_id']) {
      const text = JSON.stringify({ format: 1, fixtures: [{ data: { [name]: 'some-value' } }] });
      expect(scrubProblems(text).map((p: { rule: string }) => p.rule), name).toContain('field');
    }
    expect(scrubProblems(JSON.stringify({ data: { auth_id: '', email: null } }))).toEqual([]);
  });

  it('accepts the placeholder token in a link', () => {
    expect(scrubProblems(withUrl('https://nexus-1.weur.tb-cdn.st/dl/x/f.mp3?token=TEST-KEY'))).toEqual([]);
  });
});
