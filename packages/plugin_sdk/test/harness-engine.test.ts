// The harness engine (task REF-111): the app's sandbox shim and quickjs-ng
// compiled to WebAssembly, driven with the app's call sequence and limits.
// Spec: plugin-sdk "Local harness with the app's engine and limits".
import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { Worker } from 'node:worker_threads';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { ENGINE_VERSION, QJS, SHIM_API_VERSION } from '../src/harness/engine-constants.g.js';
import { budgetOf } from './support/performance-budget.mjs';
import {
  ALLOWED_IMPORTS,
  checkImports,
  EngineLoadError,
  EngineSandbox,
  engineModule,
  EXPECTED_IDENTITY,
} from '../src/harness/engine-wasm.js';
import type { ShimResult } from '../src/harness/engine-wasm.js';
import { HarnessEngine, HostCallRejection, PluginFault } from '../src/harness/engine.js';
import type { HarnessEngineOptions, HarnessLogEntry } from '../src/harness/engine.js';
import { getLimits, type Limits } from '../src/policy/limits.js';
import { casesOf, loadVectors } from '../src/testing/vectors.js';

const sdkDir = fileURLToPath(new URL('..', import.meta.url));
const nativeDir = join(sdkDir, '..', 'golpo_plugin_host', 'native');
const limits = getLimits();

/** A copy of the shared limits with some watchdog values replaced. */
function withWatchdog(changes: Partial<Record<'pluginCpuBudgetMs' | 'pluginCallDeadlineMs' | 'pluginLoadDeadlineMs', number>>): Limits {
  const copy = structuredClone(limits) as { watchdog: Record<string, unknown> };
  Object.assign(copy.watchdog, changes);
  return copy as unknown as Limits;
}

/** Loads `bundle`, runs `body`, disposes. */
async function withEngine<T>(
  bundle: string,
  options: HarnessEngineOptions,
  body: (engine: HarnessEngine) => Promise<T>,
): Promise<T> {
  const engine = await HarnessEngine.load(bundle, options);
  try {
    return await body(engine);
  } finally {
    await engine.dispose();
  }
}

/** The PluginFault a promise rejects with (fails when it resolves or rejects otherwise). */
async function faultOf(p: Promise<unknown>): Promise<PluginFault> {
  try {
    await p;
  } catch (e) {
    if (e instanceof PluginFault) return e;
    throw e;
  }
  throw new Error('expected a PluginFault, got a result');
}

// ---------------------------------------------------------------------------
// The raw engine in a worker with the engine worker's stack (test/support).

interface RawJob {
  readonly script: string;
  readonly argsJson?: string;
  readonly installHost?: boolean;
  readonly evalOnly?: boolean;
}
interface RawOutcome {
  readonly result: ShimResult;
  readonly fault: number;
  readonly evaluated: ShimResult;
  readonly crash?: string;
}

let raw: Worker;
beforeAll(() => {
  raw = new Worker(new URL('./support/raw-engine-worker.js', import.meta.url), {
    workerData: { module: engineModule() },
    resourceLimits: { stackSizeMb: 64 },
  });
});
afterAll(async () => {
  await raw.terminate();
});

function runRaw(
  jobs: readonly RawJob[],
  sandbox = { memoryBytes: 32 << 20, stackBytes: limits.sandbox.pluginStackLimitBytes, cpuBudgetMs: 5000 },
  apiVersion = '1.0',
): Promise<RawOutcome[]> {
  return new Promise((resolve, reject) => {
    raw.once('message', (m: RawOutcome[]) => resolve(m));
    raw.once('error', reject);
    raw.postMessage({ limits: sandbox, apiVersion, jobs });
  });
}

// ---------------------------------------------------------------------------

describe('engine identity and build', () => {
  it('reports the shim API version and quickjs-ng version of the native sources', () => {
    // Read straight from the C headers here, independently of the generator.
    const header = readFileSync(join(nativeDir, 'golpo_qjs.h'), 'utf8');
    const api = Number(/^#define GOLPO_QJS_API_VERSION (\d+)$/m.exec(header)?.[1]);
    const qjs = readFileSync(join(nativeDir, 'quickjs', 'quickjs.h'), 'utf8');
    const part = (n: string): string => new RegExp(`^#define QJS_VERSION_${n} (\\d+)$`, 'm').exec(qjs)?.[1] ?? '?';
    const version = `${part('MAJOR')}.${part('MINOR')}.${part('PATCH')}`;
    expect(SHIM_API_VERSION).toBe(api);
    expect(ENGINE_VERSION).toBe(version);
    const sb = EngineSandbox.create({ memoryBytes: 8 << 20, stackBytes: 256 << 10, cpuBudgetMs: 1000 });
    try {
      expect(sb.identity).toEqual({ shimApiVersion: api, engineVersion: version });
      expect(sb.identity).toEqual(EXPECTED_IDENTITY);
    } finally {
      sb.free();
    }
  });

  it('refuses an engine whose shim API version differs from the expected one', () => {
    const create = () =>
      EngineSandbox.create(
        { memoryBytes: 8 << 20, stackBytes: 256 << 10, cpuBudgetMs: 1000 },
        { expected: { shimApiVersion: SHIM_API_VERSION + 1, engineVersion: ENGINE_VERSION } },
      );
    expect(create).toThrow(EngineLoadError);
    expect(create).toThrow(`shim API version ${SHIM_API_VERSION}, expected ${SHIM_API_VERSION + 1}`);
    expect(create).toThrow(/npm run build:engine/);
  });

  it('refuses an engine whose quickjs-ng version differs from the expected one', () => {
    const create = () =>
      EngineSandbox.create(
        { memoryBytes: 8 << 20, stackBytes: 256 << 10, cpuBudgetMs: 1000 },
        { expected: { shimApiVersion: SHIM_API_VERSION, engineVersion: '0.0.1' } },
      );
    expect(create).toThrow(`quickjs-ng ${ENGINE_VERSION}, expected 0.0.1`);
  });

  it('imports only the allowed WASI functions and refuses a module that imports anything else', () => {
    const imports = WebAssembly.Module.imports(engineModule());
    for (const imp of imports) {
      expect(imp.module).toBe('wasi_snapshot_preview1');
      expect(ALLOWED_IMPORTS).toContain(imp.name);
    }
    // (module (type (func)) (import "env" "f" (func (type 0))))
    const foreign = new WebAssembly.Module(
      new Uint8Array([
        0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00, 0x01, 0x04, 0x01, 0x60, 0x00, 0x00, 0x02, 0x09, 0x01, 0x03, 0x65,
        0x6e, 0x76, 0x01, 0x66, 0x00, 0x00,
      ]),
    );
    expect(() => checkImports(foreign)).toThrow('imports env.f (function), which is not allowed');
  });

  it('has a fixed linear memory sized for the heap limit of limits.json', () => {
    const provenance = JSON.parse(readFileSync(join(sdkDir, 'engine', 'provenance.json'), 'utf8')) as {
      memory: { linearMemoryBytes: number };
    };
    const sb = EngineSandbox.create({ memoryBytes: 8 << 20, stackBytes: 256 << 10, cpuBudgetMs: 1000 });
    try {
      expect(sb.linearMemoryBytes).toBe(provenance.memory.linearMemoryBytes);
      expect(sb.linearMemoryBytes).toBeGreaterThan(limits.sandbox.pluginHeapLimitBytes * 1.25);
    } finally {
      sb.free();
    }
    expect(WebAssembly.Module.exports(engineModule()).filter((e) => e.kind === 'memory')).toHaveLength(1);
  });

  it('check:engine passes now and fails when a recorded source hash no longer matches', () => {
    const script = join(sdkDir, 'scripts', 'engine-provenance.mjs');
    const ok = spawnSync(process.execPath, [script, '--check'], { encoding: 'utf8' });
    expect(ok.stderr).toBe('');
    expect(ok.status).toBe(0);

    const record = JSON.parse(readFileSync(join(sdkDir, 'engine', 'provenance.json'), 'utf8')) as {
      sources: Record<string, string>;
    };
    record.sources['packages/golpo_plugin_host/native/golpo_qjs.c'] = '0'.repeat(64);
    const tampered = join(mkdtempSync(join(tmpdir(), 'engine-provenance-')), 'provenance.json');
    writeFileSync(tampered, JSON.stringify(record));
    const stale = spawnSync(process.execPath, [script, '--check', '--provenance', tampered], { encoding: 'utf8' });
    expect(stale.status).toBe(1);
    expect(stale.stderr).toContain('packages/golpo_plugin_host/native/golpo_qjs.c changed since the engine was built');
    expect(stale.stderr).toContain('npm run build:engine');
  });
});

describe('same limits as the app: runaway loop', () => {
  // The upper bound below is wall-clock time, so a heavily loaded machine
  // (several gates at once) can overshoot it. The test retries instead of
  // widening the bound.
  it('aborts an endless loop in an entry point with plugin-fault cpu-limit within the CPU budget, then reloads', { retry: 2 }, async () => {
    const budget = limits.watchdog.pluginCpuBudgetMs;
    await withEngine(
      'function search() { for (;;) {} }\nfunction ok() { return 1; }',
      { entryPoints: ['search', 'ok'] },
      async (engine) => {
        const started = performance.now();
        const fault = await faultOf(engine.call('search', [{ query: 'x' }]));
        const elapsed = performance.now() - started;
        expect(fault.code).toBe('plugin-fault');
        expect(fault.reason).toBe('cpu-limit');
        expect(fault.entryPoint).toBe('search');
        expect(elapsed).toBeGreaterThanOrEqual(budget * 0.9);
        expect(elapsed).toBeLessThan(budget + budgetOf(5000));
        // Design D4: the faulted runtime is gone; the next call gets a fresh one.
        expect(engine.loaded).toBe(false);
        await expect(engine.call('ok')).resolves.toBe(1);
        expect(engine.loaded).toBe(true);
      },
    );
  });

  const short = withWatchdog({ pluginCpuBudgetMs: 200 });

  it.each([
    ['a catch block', 'function run() { try { for (;;) {} } catch (e) { return "caught"; } }'],
    ['a finally block', 'function run() { try { for (;;) {} } finally { for (;;) {} } }'],
    ['a promise job', 'async function run() { await null; for (;;) {} }'],
    ['a regular expression', 'function run() { return /(a+)+$/.test("a".repeat(40) + "b"); }'],
    ['a getter on the result', 'function run() { return { get a() { for (;;) {} } }; }'],
  ])('a loop in %s cannot escape the budget', async (_what, bundle) => {
    await withEngine(bundle, { entryPoints: ['run'], limits: short }, async (engine) => {
      const fault = await faultOf(engine.call('run'));
      // The getter is never called: the serializer refuses it unread.
      expect(fault.reason).toBe(bundle.includes('get a()') ? 'invalid-output' : 'cpu-limit');
    });
  });

  it('aborts endless top-level code at load with cpu-limit', async () => {
    const fault = await faultOf(HarnessEngine.load('for (;;) {}', { limits: short }));
    expect(fault.reason).toBe('cpu-limit');
  });

  it('charges no CPU while the call waits for the host', async () => {
    const bundle = 'async function run() { await host.slow(); await host.slow(); return "done"; }';
    const onHostCall = () => new Promise((resolve) => setTimeout(() => resolve(null), 150));
    await withEngine(bundle, { entryPoints: ['run'], hostMembers: ['slow'], onHostCall, limits: short }, async (engine) => {
      await expect(engine.call('run')).resolves.toBe('done');
    });
  });

  it('ends a call that waits past its wall-clock deadline with timeout, stopping the worker', async () => {
    const bundle = 'async function run() { return await host.never(); }\nfunction ok() { return 2; }';
    const timed = withWatchdog({ pluginCallDeadlineMs: 300 });
    await withEngine(
      bundle,
      { entryPoints: ['run'], hostMembers: ['never'], onHostCall: () => new Promise(() => undefined), limits: timed },
      async (engine) => {
        const fault = await faultOf(engine.call('run'));
        expect(fault.reason).toBe('timeout');
        expect(fault.message).toContain('300 ms deadline');
        expect(engine.loaded).toBe(false);
        await expect(engine.call('ok')).resolves.toBe(2);
      },
    );
  });

  it('ends at once, with timeout, a call whose promise can never settle', async () => {
    await withEngine('function run() { return new Promise(() => {}); }', { entryPoints: ['run'] }, async (engine) => {
      const fault = await faultOf(engine.call('run'));
      expect(fault.reason).toBe('timeout');
      expect(fault.message).toContain('can never settle');
      expect(engine.loaded).toBe(true);
    });
  });
});

describe('same limits as the app: stack, memory and values', () => {
  it('makes a stack overflow an uncatchable memory-limit fault', async () => {
    const bundle =
      'var ran = 0;\nfunction f() { return f() + 1; }\n' +
      'function run() { try { f(); } catch (e) { return "caught"; } finally { ran++; } }\nfunction count() { return ran; }';
    await withEngine(bundle, { entryPoints: ['run'] }, async (engine) => {
      const fault = await faultOf(engine.call('run'));
      expect(fault.reason).toBe('memory-limit');
      expect(fault.message).toContain('stack');
      await expect(engine.call('count')).resolves.toBe(0);
    });
  });

  it.each([
    ['deep JSON.parse', 'JSON.parse("[".repeat(1000000))'],
    ['a deep regular expression', 'new RegExp("(?:".repeat(100000))'],
    ['a deeply nested script', 'eval("(".repeat(1000000))'],
  ])('%s hits the shim stack limit, never the host stack', async (_what, expr) => {
    await withEngine(`function run() { try { return ${expr}; } catch (e) { return "caught"; } }`, {}, async (engine) => {
      const fault = await faultOf(engine.call('run'));
      expect(fault.reason).toBe('memory-limit');
    });
  });

  it('makes running out of heap an uncatchable memory-limit fault', async () => {
    const bundle =
      'function run() { const a = []; try { for (;;) a.push(new Array(100000).fill(a.length)); } catch (e) { return "caught"; } }';
    await withEngine(bundle, {}, async (engine) => {
      const fault = await faultOf(engine.call('run'));
      expect(fault.reason).toBe('memory-limit');
    });
  });

  it.each([
    ['too many bytes', `"x".repeat(${limits.sandbox.maxPluginValueBytes})`],
    ['too deep', `${'['.repeat(limits.sandbox.maxPluginValueDepth + 1)}${']'.repeat(limits.sandbox.maxPluginValueDepth + 1)}`],
    ['too many items', `new Array(${limits.sandbox.maxPluginValueItems + 1}).fill(0)`],
  ])('refuses a result with %s as output-limit; the runtime stays', async (_what, expr) => {
    await withEngine(`function run() { return ${expr}; }\nfunction ok() { return 3; }`, {}, async (engine) => {
      const fault = await faultOf(engine.call('run'));
      expect(fault.reason).toBe('output-limit');
      expect(engine.loaded).toBe(true);
      await expect(engine.call('ok')).resolves.toBe(3);
    });
  });

  it('refuses call arguments beyond the value limits before any plugin code runs', async () => {
    await withEngine('var ran = false;\nfunction run(a) { ran = true; return 1; }\nfunction didRun() { return ran; }', {}, async (engine) => {
      const deep = JSON.parse(`${'['.repeat(limits.sandbox.maxPluginValueDepth + 1)}${']'.repeat(limits.sandbox.maxPluginValueDepth + 1)}`) as unknown;
      const fault = await faultOf(engine.call('run', [deep]));
      expect(fault.reason).toBe('runtime-error');
      expect(fault.message).toContain('call arguments refused');
      await expect(engine.call('didRun')).resolves.toBe(false);
    });
  });
});

describe('no ambient authority', () => {
  const surface = loadVectors('sandbox-results.json').header['globalSurface'] as {
    ownKeys: string[];
    forbidden: string[];
  };

  it("has exactly the app's global surface (shared with the Dart shim test)", async () => {
    const [plain, withHost] = await runRaw([
      { script: 'Reflect.ownKeys(globalThis).map(String).sort()', installHost: false, evalOnly: true },
      { script: 'Reflect.ownKeys(globalThis).map(String).sort()', evalOnly: true },
    ]);
    expect(plain?.result.code).toBe(QJS.OK);
    expect(JSON.parse(plain?.result.json ?? 'null')).toEqual([...surface.ownKeys, 'Symbol(Symbol.toStringTag)'].sort());
    expect(JSON.parse(withHost?.result.json ?? 'null')).toEqual([...surface.ownKeys, 'Symbol(Symbol.toStringTag)', 'host'].sort());
  });

  it('reads globalThis.fetch, require and process as undefined, like every other Node, Deno, Bun and browser global', async () => {
    const names = [...surface.forbidden, 'global', 'fetch', 'require', 'process', 'Deno', 'Bun', 'console', 'setTimeout', 'WebAssembly'];
    const bundle = `function probe(name) {
      const viaFunction = Function('return this')();
      const viaConstructor = (async function () {}).constructor;
      return [typeof globalThis[name], name in globalThis, typeof viaFunction[name], typeof viaConstructor];
    }`;
    await withEngine(bundle, { entryPoints: ['probe'] }, async (engine) => {
      for (const name of names) {
        await expect(engine.call('probe', [name]), name).resolves.toEqual(['undefined', false, 'undefined', 'function']);
      }
      expect(names).toEqual(expect.arrayContaining(['fetch', 'require', 'process', 'Deno', 'Bun', 'console', 'setTimeout', 'WebAssembly']));
    });
  });

  it('cannot load modules: dynamic import() rejects and a static import does not parse', async () => {
    const bundle = `async function run(spec) { try { await import(spec); return 'loaded'; } catch (e) { return String(e); } }`;
    await withEngine(bundle, { entryPoints: ['run'] }, async (engine) => {
      for (const spec of ['node:fs', 'fs', './x.js', 'data:text/javascript,1']) {
        await expect(engine.call('run', [spec])).resolves.toContain('could not load module');
      }
    });
    const fault = await faultOf(HarnessEngine.load('import fs from "node:fs";'));
    expect(fault.reason).toBe('exception');
    expect(fault.message).toContain('SyntaxError');
  });

  it('keeps eval and Function, as the app does, without giving them more authority', async () => {
    const bundle = `function run() { return [eval('1 + 1'), Function('return typeof require')(), (0, eval)('typeof process')]; }`;
    await withEngine(bundle, {}, async (engine) => {
      await expect(engine.call('run')).resolves.toEqual([2, 'undefined', 'undefined']);
    });
  });

  it('gives the plugin only the host object the harness installs', async () => {
    const logs: HarnessLogEntry[] = [];
    const bundle = `async function run(x) {
      host.log.info('hello', { x });
      return [Object.isFrozen(host), host.apiVersion, Object.keys(host).sort(), await host.echo(x)];
    }`;
    await withEngine(
      bundle,
      { entryPoints: ['run'], hostMembers: ['echo'], onHostCall: (member, args) => ({ member, args }), onLog: (e) => logs.push(e) },
      async (engine) => {
        await expect(engine.call('run', [{ q: 1 }])).resolves.toEqual([
          true,
          '1.0',
          ['PluginError', 'apiVersion', 'echo', 'log'],
          { member: 'echo', args: [{ q: 1 }] },
        ]);
        expect(logs).toEqual([{ member: 'log.info', flags: 0, args: ['hello', { x: { q: 1 } }], callId: 1 }]);
      },
    );
  });

  it('installs read-only string values such as auth.callbackUrl, as the app does', async () => {
    const bundle = `function run() {
      let wrote = 'no';
      try { host.auth.callbackUrl = 'x'; } catch (e) { wrote = e.name; }
      return [host.auth.callbackUrl, wrote, Object.isFrozen(host.auth)];
    }`;
    await withEngine(bundle, { hostValues: { 'auth.callbackUrl': 'golpo://callback/p' } }, async (engine) => {
      await expect(engine.call('run')).resolves.toEqual(['golpo://callback/p', 'TypeError', true]);
    });
    const fault = await faultOf(HarnessEngine.load('', { hostValues: { 'auth.callbackUrl': 'caf\u00e9' } }));
    expect(fault.detail).toBe('host value auth.callbackUrl could not be defined');
  });

  it('rejects the plugin promise with a host-made PluginError when the host refuses, or its value breaks the limits', async () => {
    const bundle = `async function run() {
      const out = [];
      try { await host.echo('a'); } catch (e) { out.push([e.name, e.code, e.reason, e.message]); }
      try { await host.big(); } catch (e) { out.push([e.name, e.code, e.reason]); }
      return out;
    }`;
    const onHostCall = (member: string): unknown => {
      if (member === 'echo') throw new HostCallRejection({ code: 'network', reason: 'offline', message: 'no network' });
      return 'x'.repeat(limits.sandbox.maxPluginValueBytes);
    };
    await withEngine(bundle, { hostMembers: ['echo', 'big'], onHostCall }, async (engine) => {
      await expect(engine.call('run')).resolves.toEqual([
        ['PluginError', 'network', 'offline', 'no network'],
        ['PluginError', 'plugin-fault', 'output-limit'],
      ]);
    });
  });
});

describe('getter in a result is rejected as the app rejects it', () => {
  it('refuses a result with an accessor as invalid-output without calling the getter', async () => {
    const bundle =
      'var calls = 0;\nfunction search() { return { items: [{ get title() { calls++; return "t"; } }] }; }\nfunction count() { return calls; }';
    await withEngine(bundle, { entryPoints: ['search'] }, async (engine) => {
      const fault = await faultOf(engine.call('search', [{ query: 'q' }]));
      expect(fault.reason).toBe('invalid-output');
      expect(fault.detail).toBe('accessor property (getter or setter) at $.items[0].title');
      expect(engine.loaded).toBe(true);
      await expect(engine.call('count')).resolves.toBe(0);
    });
  });

  it('reports a thrown PluginError with its record, as the app reads it', async () => {
    const bundle = 'function run() { throw host.PluginError("rate-limited", "slow down", { retryAfterSeconds: 30 }); }';
    await withEngine(bundle, {}, async (engine) => {
      const fault = await faultOf(engine.call('run'));
      expect(fault.reason).toBe('exception');
      expect(fault.thrown).toEqual({
        name: 'PluginError',
        message: 'slow down',
        origin: 'plugin',
        code: 'rate-limited',
        retryAfterSeconds: 30,
      });
    });
  });

  it('reports a required entry point that is missing or an accessor at load', async () => {
    const missing = await faultOf(HarnessEngine.load('function other() {}', { entryPoints: ['search'] }));
    expect(missing.reason).toBe('missing-entry-point');
    expect(missing.entryPoint).toBe('search');
    const accessor = await faultOf(
      HarnessEngine.load('Object.defineProperty(globalThis, "search", { get() { return () => 1; } });', {
        entryPoints: ['search'],
      }),
    );
    expect(accessor.detail).toBe('search is an accessor, not a function');
  });

  describe('shared vectors (sandbox-results.json, also run by the Dart shim test)', () => {
    const vectors = loadVectors('sandbox-results.json');
    const sandbox = vectors.header['sandbox'] as { memoryBytes: number; stackBytes: number; cpuBudgetMs: number };
    const apiVersion = vectors.header['apiVersion'] as string;
    const cases = casesOf(vectors, 'cases');
    let outcomes: RawOutcome[] = [];

    beforeAll(async () => {
      outcomes = await runRaw(
        cases.map((c) => ({ script: c['script'] as string, ...(typeof c['argsJson'] === 'string' ? { argsJson: c['argsJson'] } : {}) })),
        sandbox,
        apiVersion,
      );
    });

    const named = (table: Readonly<Record<string, unknown>>, prefix: string, name: unknown): unknown =>
      table[`${prefix}${String(name)}`];

    it('covers getters, proxies, toJSON, __proto__, cycles, sparse arrays, BigInt and symbols', () => {
      const names = cases.map((c) => c.name);
      expect(names).toEqual(
        expect.arrayContaining(['getter', 'proxy', 'own-tojson-function', 'prototype-tojson-ignored', 'proto-own-key', 'cycle', 'sparse-array', 'bigint', 'symbol-value', 'symbol-key']),
      );
    });

    it.each(cases.map((c, i) => [c.name, c, i] as const))('%s', (_name, c, i) => {
      const o = outcomes[i];
      if (o === undefined) throw new Error(`no outcome for ${c.name}`);
      const e = c['expected'] as Record<string, unknown>;
      const r = o.result;
      const where = `${c.name}: ${JSON.stringify(o)}`;
      expect(o.crash, where).toBeUndefined();
      expect([QJS.OK, QJS.E_REJECTED], where).toContain(o.evaluated.code);
      expect(r.code, where).toBe(named(QJS, '', e['code']));
      if ('json' in e) expect(r.json, where).toBe(e['json']);
      if (typeof e['reason'] === 'string') expect(r.reason, where).toBe(named(QJS, 'REASON_', e['reason']));
      if (typeof e['detail'] === 'string') expect(r.detail, where).toBe(named(QJS, 'DETAIL_', e['detail']));
      if ('path' in e) expect(r.path, where).toBe(e['path']);
      if (typeof e['name'] === 'string') expect(r.name, where).toBe(e['name']);
      if (typeof e['message'] === 'string') expect(r.message, where).toBe(e['message']);
      if (typeof e['fault'] === 'string') expect(o.fault, where).toBe(named(QJS, '', e['fault']));
    });
  });
});
