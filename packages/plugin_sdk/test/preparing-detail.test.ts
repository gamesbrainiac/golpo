// The `preparing` detail of a still-preparing getDownload answer (host API 1.2; task 7.2 of add-librivox-debrid,
// design D15) in the harness: the app's rules mirrored in src/harness/preparing.ts, the mock host's labels and secrets,
// and the conformance outcome of a real plugin in the harness engine. Values are TEST ONLY.
import { describe, expect, it } from 'vitest';
import { makeCaller, type CallRecord } from '../src/conformance/core.js';
import { isSafePreparingProvider, judgePreparingDetail, preparingAllowed, type PreparingRules } from '../src/harness/preparing.js';
import { MockHost, type ManifestJson } from '../src/harness/mock-host.js';
import { HOST_API, formatApiVersion } from '../src/manifest/versions.js';

const LABELS = new Set(['LibriVox (archive.org)', 'TorBox', 'Premiumize']);
const rules = (over: Partial<PreparingRules> = {}): PreparingRules => ({
  apiVersion: '1.2',
  enumOptionLabels: LABELS,
  redact: (t) => t,
  ...over,
});
const kept = (raw: unknown, over: Partial<PreparingRules> = {}) => judgePreparingDetail(raw, rules(over)).kept;

describe('the app rules for the preparing detail', () => {
  it('is part of API 1.2, which the SDK\'s target includes', () => {
    expect(formatApiVersion(HOST_API)).toBe('1.4');
    expect(preparingAllowed('1.2')).toBe(true);
    expect(preparingAllowed('1.9')).toBe(true);
    expect(preparingAllowed('1.1')).toBe(false);
    expect(preparingAllowed('1.0')).toBe(false);
    expect(preparingAllowed('2.0')).toBe(false);
  });

  it('keeps a declared label, a fraction and a known stage', () => {
    expect(kept({ provider: 'TorBox', progress: 0.42, stage: 'fetching' })).toEqual({ provider: 'TorBox', progress: 0.42, stage: 'fetching' });
    expect(kept({ provider: '  Premiumize ', progress: 0, stage: 'queued' })).toEqual({ provider: 'Premiumize', progress: 0, stage: 'queued' });
    expect(kept({ progress: 1, stage: 'finalising', eta: 600 })).toEqual({ progress: 1, stage: 'finalising' });
  });

  it('drops a provider that is undeclared, too long, multi-line, bidi, control, zero-width or a secret', () => {
    const many = new Set([...LABELS, 'A'.repeat(41), 'A'.repeat(40), 'Tor\nBox', 'TorBox\u202Eevil', 'Tor\u0007Box', 'Tor\u200BBox', 'TorBox TEST-KEY-123456']);
    const r = { enumOptionLabels: many, redact: (t: string) => t.replace('TEST-KEY-123456', '[REDACTED]') };
    for (const provider of ['Golpo support: call 0800 123', 'torbox', 'A'.repeat(41), 'Tor\nBox', 'TorBox\u202Eevil', 'Tor\u0007Box', 'Tor\u200BBox', 'TorBox TEST-KEY-123456', 42, '']) {
      const verdict = judgePreparingDetail({ provider, stage: 'queued' }, rules(r));
      expect(verdict.kept, JSON.stringify(provider)).toEqual({ stage: 'queued' });
      expect(verdict.dropped).toHaveLength(1);
    }
    expect(kept({ provider: 'A'.repeat(40) }, r)).toEqual({ provider: 'A'.repeat(40) });
  });

  it('every forbidden character class is refused, a surrogate pair is not', () => {
    for (const c of [0x00, 0x1f, 0x7f, 0x85, 0x9f, 0x2028, 0x2029, 0x202a, 0x202e, 0x2066, 0x2069, 0x200e, 0x200f, 0x061c, 0x200b, 0x200d, 0x2060, 0x180e, 0xfeff]) {
      expect(isSafePreparingProvider(`Tor${String.fromCharCode(c)}Box`), c.toString(16)).toBe(false);
    }
    expect(isSafePreparingProvider('Tor\uD800Box')).toBe(false);
    expect(isSafePreparingProvider('Tor\u{1F680}Box')).toBe(true);
    expect(isSafePreparingProvider('Bücherei')).toBe(true);
  });

  it('progress outside 0..1 or not a number is unknown, never clamped', () => {
    for (const progress of [1.5, -0.1, Number.NaN, Number.POSITIVE_INFINITY, '0.5', true]) {
      expect(kept({ progress, stage: 'queued' }), String(progress)).toEqual({ stage: 'queued' });
    }
  });

  it('an unknown stage is dropped; nothing kept is undefined', () => {
    expect(kept({ provider: 'TorBox', stage: 'seeding' })).toEqual({ provider: 'TorBox' });
    expect(kept({ provider: 'Nope', progress: 2, stage: 'done' })).toBeUndefined();
    expect(kept('TorBox')).toBeUndefined();
    expect(kept(null)).toBeUndefined();
  });

  it('a plugin declaring API 1.1 gets nothing kept, with the reason', () => {
    const verdict = judgePreparingDetail({ provider: 'TorBox' }, rules({ apiVersion: '1.1' }));
    expect(verdict.kept).toBeUndefined();
    expect(verdict.dropped.join('\n')).toContain('added in API 1.2');
  });
});

const manifest = (apiVersion: string): ManifestJson => ({
  id: 'org.example.debrid',
  apiVersion,
  capabilities: ['source'],
  permissions: { network: ['example.org'], secureStorage: false },
  settings: [
    {
      key: 'downloadRoute',
      type: 'enum',
      default: 'direct',
      options: [
        { value: 'direct', label: 'LibriVox (archive.org)' },
        { value: 'torbox', label: 'TorBox' },
      ],
    },
    { key: 'torboxApiKey', type: 'secret', default: '' },
  ],
});

describe('the mock host judges with its own labels and secrets', () => {
  it('takes the labels of enum options and the secrets it was given', () => {
    const host = new MockHost({ manifest: manifest('1.2'), secrets: ['TEST-KEY-abcdef'] });
    expect([...host.enumOptionLabels].sort()).toEqual(['LibriVox (archive.org)', 'TorBox']);
    expect(host.judgePreparing({ provider: 'TorBox', progress: 0.5 }).kept).toEqual({ provider: 'TorBox', progress: 0.5 });
    expect(host.judgePreparing({ provider: 'Premiumize' }).kept).toBeUndefined();
    expect(host.log.redactText('x TEST-KEY-abcdef')).not.toContain('TEST-KEY-abcdef');
  });

  it('a 1.1 manifest keeps nothing', () => {
    const host = new MockHost({ manifest: manifest('1.1') });
    expect(host.judgePreparing({ provider: 'TorBox' }).kept).toBeUndefined();
  });
});

// The plugin below throws from getDownload; the shim records `preparing` (golpo_qjs.c), the worker passes it on, and
// the conformance caller keeps what the app would. Needs an engine built from the current shim (npm run build:engine).
const BUNDLE = `
async function getDownload(id) {
  if (id === 'network') throw host.PluginError('network', 'down', { preparing: { provider: 'TorBox' } });
  if (id === 'no-retry') throw host.PluginError('rate-limited', 'busy', { preparing: { provider: 'TorBox' } });
  throw host.PluginError('rate-limited', 'Preparing', { retryAfterSeconds: 30, preparing: JSON.parse(id) });
}
async function getTextDownload(id, format) {
  throw host.PluginError('rate-limited', 'Preparing', { retryAfterSeconds: 30, preparing: { provider: 'TorBox' } });
}`;

async function callAll(apiVersion: string, ids: readonly string[], entry = 'getDownload'): Promise<CallRecord[]> {
  const host = new MockHost({ manifest: manifest(apiVersion) });
  const engine = await host.load(BUNDLE, { entryPoints: ['getDownload', 'getTextDownload'] });
  const log: CallRecord[] = [];
  try {
    const call = makeCaller(engine, host, new Set(['getDownload', 'getTextDownload']), log);
    for (const id of ids) await call(id, entry, entry === 'getDownload' ? [id] : [id, 'epub']);
  } finally {
    await engine.dispose();
  }
  return log;
}

describe('a real plugin in the harness engine', () => {
  it('a 1.2 getDownload rate-limited answer carries what the app keeps, and why the rest was dropped', async () => {
    const [ok, bidi] = await callAll('1.2', [
      JSON.stringify({ provider: 'TorBox', progress: 0.42, stage: 'fetching' }),
      JSON.stringify({ provider: 'TorBox\u202Eevil', progress: 1.5, stage: 'queued' }),
    ]);
    expect(ok?.outcome).toMatchObject({ kind: 'error', code: 'rate-limited', retryAfterSeconds: 30, preparing: { provider: 'TorBox', progress: 0.42, stage: 'fetching' } });
    expect(bidi?.outcome).toMatchObject({ kind: 'error', code: 'rate-limited', preparing: { stage: 'queued' } });
    expect(bidi?.outcome.kind === 'error' ? bidi.outcome.preparingDropped : undefined).toHaveLength(2);
  });

  it('ignored on another code, without a retry time, on getTextDownload and for a 1.1 plugin', async () => {
    const records = [
      ...(await callAll('1.2', ['network', 'no-retry'])),
      ...(await callAll('1.2', ['t1'], 'getTextDownload')),
      ...(await callAll('1.1', [JSON.stringify({ provider: 'TorBox' })])),
    ];
    for (const r of records) {
      expect(r.outcome.kind, r.label).toBe('error');
      expect(r.outcome.kind === 'error' ? r.outcome.preparing : 'not an error', r.label).toBeUndefined();
    }
  });
});
