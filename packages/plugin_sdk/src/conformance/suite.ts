// The conformance suite: loads a plugin bundle in the
// harness engine with a mock host built from its manifest, exercises the entry points of every declared
// capability the way the app's gateway does, and judges what comes back with the app's own rules (the contract
// validators of src/contracts, the error taxonomy of host-api-v1.md section 5, the sandbox limits). Capabilities
// the manifest does not declare are not touched.
import { type ContractContext, itemTagsAllowed } from '../contracts/index.js';
import { type HarnessEngine, PluginFault } from '../harness/engine.js';
import type { Fixture } from '../harness/fixtures.js';
import { type LiveOptions, liveSignInCallback, liveTransport } from '../harness/live-transport.js';
import { MockHost } from '../harness/mock-host.js';
import { systemClock } from '../harness/clock.js';
import { getLimits } from '../policy/limits.js';
import { DomainAllowlist } from '../manifest/allowlist.js';
import type { Capability, PluginManifest } from '../manifest/parse.js';
import { type ConformanceConfig, parseConformanceConfig } from './config.js';
import { type CallRecord, CAPABILITY_ENTRY_POINTS, capabilityOf, type Context, Findings, makeCaller } from './core.js';
import type { AccountProbe } from './capabilities.js';
import { finishAccount, probeAccount, runMetadata, runProgress, runSearch, runSource, runTexts, signInSheet } from './capabilities.js';
import type { CheckResult, ConformanceReport } from './types.js';

export interface PluginUnderTest {
  readonly manifest: PluginManifest;
  /** The bundle's source text. */
  readonly bundle: string | Uint8Array;
}

export interface ConformanceOptions {
  readonly config?: ConformanceConfig;
  /** The directory of the `host.fetch` fixtures (as the author's project has it). */
  readonly fixturesDir?: string;
  readonly fixtures?: readonly Fixture[];
  /**
   * Live mode (`golpo-plugin test --live <file>`): host.fetch goes to a real service on this machine (liveTransport)
   * and the sign-in sheet signs in on it, instead of answering from fixtures. The system clock is used so the service's
   * own time and the plugin's agree. The request rules of the app still apply.
   */
  readonly live?: LiveOptions;
}

const CAPABILITY_ORDER: readonly Capability[] = ['search', 'source', 'account', 'metadata', 'progress-sync', 'texts'];

/** The first names of the members of `host` that a bundle may name. A test keeps this list equal to `types/host.d.ts`. */
export const HOST_ROOTS = ['apiVersion', 'PluginError', 'log', 'fetch', 'storage', 'secureStorage', 'auth', 'settings', 'crypto'];

/** The members of `host` a bundle's text refers to (`host.fetch`, `host.secureStorage`), by first name. */
export function referencedHostMembers(bundle: string): string[] {
  const found = new Set<string>();
  const code = bundle
    .split('\n')
    .filter((line) => !/^\s*(?:\/\/|\*|\/\*)/.test(line))
    .join('\n');
  for (const m of code.matchAll(/(?<![\w$.])host[ \t]*\.[ \t]*([A-Za-z_$][\w$]*)/g)) found.add(m[1] as string);
  return [...found].sort();
}

const grantHint: Readonly<Record<string, string>> = {
  fetch: 'a permissions.network entry',
  secureStorage: 'permissions.secureStorage: true',
  auth: 'the "account" capability',
};

/**
 * Loads the bundle, requiring the entry points of the declared capabilities one at a time so that every missing one
 * is found; returns the engine (with the entry points that exist) or the fault that stopped the load.
 */
async function loadBundle(
  host: MockHost,
  bundle: string | Uint8Array,
  wanted: readonly string[],
): Promise<{ engine: HarnessEngine; present: Set<string> } | { fault: PluginFault }> {
  let required = [...wanted];
  for (;;) {
    try {
      const engine = await host.load(bundle, { entryPoints: required });
      return { engine, present: new Set(required) };
    } catch (e) {
      if (!(e instanceof PluginFault)) throw e;
      if (e.reason !== 'missing-entry-point' || e.entryPoint === undefined || !required.includes(e.entryPoint)) return { fault: e };
      required = required.filter((r) => r !== e.entryPoint);
    }
  }
}

/** Runs every check of the declared capabilities against `plugin`. */
export async function runConformance(plugin: PluginUnderTest, options: ConformanceOptions = {}): Promise<ConformanceReport> {
  const { manifest } = plugin;
  const config = options.config ?? parseConformanceConfig(undefined);
  const declared = CAPABILITY_ORDER.filter((c) => manifest.capabilities.includes(c));
  const sheet: AccountProbe['sheet'] = { requests: [], problems: [] };
  const live = options.live;
  const transport = live === undefined ? undefined : liveTransport(live);
  const fetchLimits = { maxBytes: getLimits().fetch.fetchMaxResponseBytes, deadlineMs: getLimits().fetch.fetchDeadlineMs };
  const host = new MockHost({
    manifest,
    ...(transport === undefined ? {} : { live: transport, clock: systemClock }),
    ...(options.fixturesDir === undefined ? {} : { fixturesDir: options.fixturesDir }),
    ...(options.fixtures === undefined ? {} : { fixtures: options.fixtures }),
    settings: config.settings,
    secrets: config.secrets,
    openSignIn: signInSheet({
      pluginId: manifest.id,
      signInHosts: manifest.permissions.signInDomains,
      callbackQuery: config.account.callbackQuery,
      problems: sheet.problems,
      requests: sheet.requests,
      ...(transport === undefined || live?.signIn === undefined ? {} : { live: (url: string) => liveSignInCallback(transport, url, live.signIn as NonNullable<LiveOptions['signIn']>, fetchLimits) }),
    }),
  });
  host.secureStorage?.seed(config.secureStorage);

  const bundleText = typeof plugin.bundle === 'string' ? plugin.bundle : new TextDecoder().decode(plugin.bundle);
  const checks: CheckResult[] = [];
  const loadF = new Findings();
  const wanted = [...new Set(declared.flatMap((c) => CAPABILITY_ENTRY_POINTS[c]))];
  const loaded = await loadBundle(host, plugin.bundle, wanted);

  let engine: HarnessEngine | undefined;
  const records: CallRecord[] = [];
  try {
    if ('fault' in loaded) {
      loadF.failures.push(
        `the bundle did not load: ${loaded.fault.message}. The app would record plugin-fault reason ${loaded.fault.reason} and never call the plugin.`,
      );
    } else {
      engine = loaded.engine;
      loadF.notes.push(`evaluated; exports ${[...loaded.present].sort().join(', ') || 'no entry point'}`);
    }
    checks.push(loadF.result('bundle.load', undefined, 'The bundle evaluates in the sandbox without an error, a CPU or a memory fault'));

    const byCapability = new Map<Capability, CheckResult[]>();
    if (engine !== undefined && !('fault' in loaded)) {
      const ctx: Context = {
        host,
        engine,
        config,
        get contract(): ContractContext {
          return { allowlist: DomainAllowlist.parse(manifest.permissions.network, true), now: host.clock.now(), itemTagsAllowed: itemTagsAllowed(manifest.apiVersion) };
        },
        present: loaded.present,
        records,
        call: makeCaller(engine, host, loaded.present, records),
      };
      let account: AccountProbe | undefined;
      if (declared.includes('account')) account = await probeAccount(ctx, sheet);
      let firstId: string | undefined;
      for (const cap of declared) {
        switch (cap) {
          case 'search': {
            const out = await runSearch(ctx);
            firstId = out.firstId;
            byCapability.set(cap, out.checks);
            break;
          }
          case 'source':
            byCapability.set(cap, await runSource(ctx, firstId));
            break;
          case 'metadata':
            byCapability.set(cap, await runMetadata(ctx));
            break;
          case 'progress-sync':
            byCapability.set(cap, await runProgress(ctx));
            break;
          case 'texts':
            byCapability.set(cap, await runTexts(ctx));
            break;
          default:
        }
      }
      if (account !== undefined) byCapability.set('account', await finishAccount(ctx, account));
    } else {
      for (const cap of declared) {
        byCapability.set(
          cap,
          CAPABILITY_ENTRY_POINTS[cap].length === 0
            ? []
            : [{ id: `${cap}.entry-points`, capability: cap, description: 'The bundle exports the capability\'s entry points', status: 'skip', details: ['the bundle did not load (see bundle.load)'], warnings: [] }],
        );
      }
    }
    for (const cap of declared) checks.push(...(byCapability.get(cap) ?? []));
    checks.push(live === undefined ? fixturesCheck(host) : liveCheck(host));
    checks.push(hostMembersCheck(host, bundleText, records));
    // A failed check shows the requests of its calls, so an author sees what the plugin asked for and why it failed.
    for (let i = 0; i < checks.length; i++) {
      const c = checks[i] as CheckResult;
      if (c.status !== 'fail') continue;
      const requests =
        c.capability === undefined
          ? host.requestLog.entries
          : records.filter((r) => capabilityOf(r.entry) === c.capability).flatMap((r) => r.requests);
      if (requests.length > 0) checks[i] = { ...c, requests };
    }
  } finally {
    await engine?.dispose();
  }

  const failed = checks.filter((c) => c.status === 'fail').length;
  const warnings = checks.reduce((n, c) => n + c.warnings.length, 0);
  return {
    format: 1,
    plugin: { id: manifest.id, version: `${manifest.version.major}.${manifest.version.minor}.${manifest.version.patch}` },
    capabilities: declared,
    ok: failed === 0,
    summary: { passed: checks.filter((c) => c.status === 'pass').length, failed, skipped: checks.filter((c) => c.status === 'skip').length, warnings },
    checks,
  };
}

/** Every request the plugin made must be answered by a fixture: an unanswered one would be a live request. */
function fixturesCheck(host: MockHost): CheckResult {
  const f = new Findings();
  const unmatched = host.fetch?.unmatched ?? [];
  for (const u of [...new Map(unmatched.map((x) => [x.request, x])).values()]) {
    f.failures.push(`no fixture answers ${u.request}: record one with the SDK's record mode, or add it to the plugin's fixtures directory (the suite never reaches the network)`);
  }
  if (unmatched.length === 0) f.notes.push(`${host.calls.filter((c) => c.member === 'fetch').length} request(s), all answered by fixtures`);
  return f.result('bundle.fixtures', undefined, 'Every host.fetch request the plugin makes is answered by a recorded fixture');
}

/** Live mode: the requests went to the real service; there is no fixture to be missing. */
function liveCheck(host: MockHost): CheckResult {
  const f = new Findings();
  f.notes.push(`${host.calls.filter((c) => c.member === 'fetch').length} request(s), all answered by the live service`);
  return f.result('bundle.fixtures', undefined, 'Every host.fetch request the plugin makes is answered (live mode: by the running service, not by fixtures)');
}

/** A bundle must not use host members its manifest does not grant: they do not exist in the sandbox. */
function hostMembersCheck(host: MockHost, bundle: string, records: readonly CallRecord[]): CheckResult {
  const f = new Findings();
  const refs = referencedHostMembers(bundle);
  const granted = (root: string): boolean => host.members.some((m) => m === root || m.startsWith(`${root}.`));
  const ungranted = refs.filter((r) => HOST_ROOTS.includes(r) && !granted(r));
  const unknown = refs.filter((r) => !HOST_ROOTS.includes(r));
  const typeError = records.find((r) => r.outcome.kind === 'fault' && r.outcome.thrown?.name === 'TypeError');
  for (const r of ungranted) {
    const message = `the bundle refers to host.${r}, which this manifest does not grant (it needs ${grantHint[r] ?? 'a permission'}): the member does not exist in the sandbox`;
    if (typeError !== undefined) f.failures.push(`${message}; ${typeError.entry} threw a TypeError (${typeError.outcome.kind === 'fault' ? typeError.outcome.detail : ''})`);
    else f.warnings.push(`${message}; a call that reaches it throws a TypeError, which the app records as a plugin fault`);
  }
  for (const r of unknown) f.warnings.push(`the bundle refers to host.${r}, which is not a member of the host API`);
  if (ungranted.length === 0 && unknown.length === 0) f.notes.push('every host member the bundle names is granted by the manifest');
  return f.result('bundle.host-members', undefined, 'The bundle uses only host members its manifest grants');
}
