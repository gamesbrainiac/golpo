// What every capability's checks share: the probe that calls an entry point the way the app's
// gateway does and classifies what came back, and the judgements of the checks that apply to every capability
// (error taxonomy, limits, result shape).
//
// The classification follows the app: a call ends in a result, in a genuine `host.PluginError` with one of the
// four codes a plugin may use (`normalizePluginFailure` in services/plugin_errors.dart: not a fault), or in a
// `plugin-fault` with the reason the runtime recorded (a thrown string, an error with another code, a limit).
import type { ConformanceConfig, ExpectedError } from './config.js';
import {
  type ContractContext,
  type ContractResult,
  issueMessage,
  rejectionMessage,
} from '../contracts/index.js';
import { type HarnessEngine, PluginFault, type PluginThrown } from '../harness/engine.js';
import type { HostCallRecord, MockHost } from '../harness/mock-host.js';
import type { MockRequestEntry } from '../harness/request-log.js';
import type { PreparingDetail } from '../harness/preparing.js';
import type { Capability } from '../manifest/parse.js';
import { getLimits } from '../policy/limits.js';
import type { CheckResult, CheckStatus } from './types.js';

/** The codes a plugin may use in a `host.PluginError` without being at fault (host-api-v1.md 5.2). */
export const PLUGIN_ERROR_CODES: readonly string[] = ['auth-required', 'not-entitled', 'rate-limited', 'network'];

/** The reasons the app keeps on an error the plugin itself made (`pluginReasonVocabulary`). */
export const PLUGIN_REASONS: Readonly<Record<string, readonly string[]>> = {
  'auth-required': ['cancelled'],
  'not-entitled': ['not-found'],
  'rate-limited': [],
  network: [],
};

/** The entry points of each capability (host-api-v1.md section 2). */
export const CAPABILITY_ENTRY_POINTS: Readonly<Record<Capability, readonly string[]>> = {
  search: ['search', 'getDetails'],
  source: ['getDownload'],
  account: ['signIn', 'signOut', 'getAccount', 'acquire'],
  metadata: ['lookupMetadata'],
  'progress-sync': ['pushProgress', 'pullProgress'],
  texts: ['searchTexts', 'getTextDownload'],
};

export const capabilityOf = (entry: string): Capability | undefined =>
  (Object.keys(CAPABILITY_ENTRY_POINTS) as Capability[]).find((c) => CAPABILITY_ENTRY_POINTS[c].includes(entry));

export type FaultKind = 'not-plugin-error' | 'bad-code' | 'limit' | 'invalid-output' | 'missing-entry-point' | 'no-fixture' | 'runtime-error';

export type Outcome =
  | { readonly kind: 'ok'; readonly value: unknown }
  | {
      /** A genuine `host.PluginError` with a code the app accepts: the app reports it, no fault. */
      readonly kind: 'error';
      readonly code: string;
      readonly reason?: string;
      /** What the app keeps (whole seconds, capped); absent when the plugin gave none or an unusable one. */
      readonly retryAfterSeconds?: number;
      /** The number the plugin gave, before the app's rounding and cap. */
      readonly retryAfterGiven?: number;
      readonly origin: 'plugin' | 'host';
      readonly message: string;
      /**
       * What the app keeps of the plugin's `preparing` detail (API 1.2): set only on a `getDownload` answer of code
       * `rate-limited` with a retry time, and only when something passed the app's rules.
       */
      readonly preparing?: PreparingDetail;
      /** Why members of the plugin's `preparing` detail were dropped (empty or absent when nothing was). */
      readonly preparingDropped?: readonly string[];
    }
  | {
      readonly kind: 'fault';
      readonly faultKind: FaultKind;
      /** The `plugin-fault` reason the app records. */
      readonly reason: string;
      readonly detail: string;
      readonly thrown?: PluginThrown;
    };

/** One entry-point call of the suite. */
export interface CallRecord {
  /** What the call was for (`first page`, `details of B001`), for messages. */
  readonly label: string;
  readonly entry: string;
  readonly args: readonly unknown[];
  readonly outcome: Outcome;
  /** The host calls the plugin made during this call, in order. */
  readonly hostCalls: readonly HostCallRecord[];
  /** The requests the plugin made during this call (request log entries), in order. */
  readonly requests: readonly MockRequestEntry[];
  /** The error the scenario expects (`errors` in the config), when the call is meant to fail. */
  readonly expect?: ExpectedError;
}

/** The pieces every capability's probe and checks work with. */
export interface Context {
  readonly host: MockHost;
  readonly engine: HarnessEngine;
  readonly config: ConformanceConfig;
  readonly contract: ContractContext;
  /** The entry points the bundle exports (a missing one is reported by its capability's entry-points check). */
  readonly present: ReadonlySet<string>;
  /** Every call made so far, in order. */
  readonly records: readonly CallRecord[];
  /** Calls an entry point and records the outcome. */
  call(label: string, entry: string, args: readonly unknown[], expect?: ExpectedError): Promise<CallRecord>;
}

/**
 * What the app keeps of a `retryAfterSeconds` (`retryAfterSecondsOf`, only on a rate-limited error): nothing for a negative or non-finite value,
 * otherwise whole seconds rounded up and clamped to `maxPluginRetryAfterSeconds`. `given` is the plugin's own number.
 */
export function retryFields(given: number, honoured: boolean): { retryAfterSeconds?: number; retryAfterGiven: number } {
  const max = getLimits().logs.maxPluginRetryAfterSeconds;
  if (!honoured || !Number.isFinite(given) || given < 0) return { retryAfterGiven: given };
  return { retryAfterSeconds: given >= max ? max : Math.ceil(given), retryAfterGiven: given };
}

/**
 * The outcome with what the app keeps of the thrown `preparing` detail: only `getDownload`, only a plugin-made
 * `rate-limited` error that the app keeps a retry time of. Anywhere else the app ignores the detail, and so does the
 * report, except for a note that it was ignored.
 */
function withPreparing(outcome: Outcome, entry: string, thrown: PluginThrown | undefined, host: MockHost): Outcome {
  const raw = thrown?.preparing;
  if (raw === undefined || outcome.kind !== 'error') return outcome;
  if (entry !== 'getDownload' || outcome.code !== 'rate-limited' || outcome.origin !== 'plugin' || outcome.retryAfterSeconds === undefined) {
    return { ...outcome, preparingDropped: ['preparing is ignored: the app reads it only on a getDownload rate-limited answer with retryAfterSeconds'] };
  }
  const verdict = host.judgePreparing(raw);
  return {
    ...outcome,
    ...(verdict.kept === undefined ? {} : { preparing: verdict.kept }),
    ...(verdict.dropped.length === 0 ? {} : { preparingDropped: verdict.dropped }),
  };
}

function classify(fault: PluginFault): Outcome {
  const thrown = fault.thrown;
  switch (fault.reason) {
    case 'exception': {
      if (thrown?.origin === undefined) return { kind: 'fault', faultKind: 'not-plugin-error', reason: fault.reason, detail: fault.detail, ...(thrown === undefined ? {} : { thrown }) };
      if (thrown.code !== undefined && PLUGIN_ERROR_CODES.includes(thrown.code)) {
        return {
          kind: 'error',
          code: thrown.code,
          ...(thrown.reason === undefined ? {} : { reason: thrown.reason }),
          ...(thrown.retryAfterSeconds === undefined ? {} : retryFields(thrown.retryAfterSeconds, thrown.code === 'rate-limited')),
          origin: thrown.origin,
          message: thrown.message,
        };
      }
      const noFixture = thrown.code === 'plugin-fault' && thrown.reason === 'no-fixture';
      return { kind: 'fault', faultKind: noFixture ? 'no-fixture' : 'bad-code', reason: fault.reason, detail: fault.detail, thrown };
    }
    case 'cpu-limit':
    case 'timeout':
    case 'memory-limit':
    case 'output-limit':
      return { kind: 'fault', faultKind: 'limit', reason: fault.reason, detail: fault.detail };
    case 'invalid-output':
      return { kind: 'fault', faultKind: 'invalid-output', reason: fault.reason, detail: fault.detail };
    case 'missing-entry-point':
      return { kind: 'fault', faultKind: 'missing-entry-point', reason: fault.reason, detail: fault.detail };
    default:
      return { kind: 'fault', faultKind: 'runtime-error', reason: fault.reason, detail: fault.detail };
  }
}

/** Builds the probe's `call`: the entry point is called through the engine; a fault becomes an outcome. */
export function makeCaller(engine: HarnessEngine, host: MockHost, present: ReadonlySet<string>, log: CallRecord[]): Context['call'] {
  return async (label, entry, args, expect) => {
    const record = await callOnce(engine, host, present, label, entry, args, expect);
    log.push(record);
    return record;
  };
}

async function callOnce(
  engine: HarnessEngine,
  host: MockHost,
  present: ReadonlySet<string>,
  label: string,
  entry: string,
  args: readonly unknown[],
  expect: ExpectedError | undefined,
): Promise<CallRecord> {
  const base = { label, entry, args, ...(expect === undefined ? {} : { expect }) };
  if (!present.has(entry)) {
    const outcome: Outcome = { kind: 'fault', faultKind: 'missing-entry-point', reason: 'missing-entry-point', detail: `${entry} is not exported` };
    return { ...base, outcome, hostCalls: [], requests: [] };
  }
  const before = host.calls.length;
  const beforeRequests = host.requestLog.lastSeq;
  let outcome: Outcome;
  try {
    outcome = { kind: 'ok', value: await engine.call(entry, args) };
  } catch (e) {
    if (!(e instanceof PluginFault)) throw e;
    outcome = withPreparing(classify(e), entry, e.thrown, host);
  }
  return { ...base, outcome, hostCalls: host.calls.slice(before), requests: host.requestLog.after(beforeRequests) };
}

// ---- results ------------------------------------------------------------------------------------------

export class Findings {
  readonly failures: string[] = [];
  readonly warnings: string[] = [];
  readonly notes: string[] = [];
  /** Set when a sample call produced nothing to judge because it failed in a way another check reports. */
  skipped = false;
  /** How many results were judged; a check that skipped calls and judged none is skipped as a whole. */
  judged = 0;

  result(id: string, capability: Capability | undefined, description: string): CheckResult {
    const status: CheckStatus = this.failures.length > 0 ? 'fail' : this.skipped && this.judged === 0 ? 'skip' : 'pass';
    return {
      id,
      ...(capability === undefined ? {} : { capability }),
      description,
      status,
      details: status === 'pass' ? this.notes : [...this.failures, ...this.notes],
      warnings: this.warnings,
    };
  }
}

const article = (word: string): string => (/^[aeiou]/i.test(word) ? 'an' : 'a');

const at = (r: CallRecord): string => (r.label === r.entry ? r.entry : `${r.entry} (${r.label})`);

function thrownText(t: PluginThrown | undefined, detail: string): string {
  if (t === undefined) return detail === '' ? 'a value' : `"${detail}"`;
  const text = [t.name, t.message].filter((s) => s !== '').join(': ');
  return text === '' ? 'an empty error' : `"${text}"`;
}

/** The sentence that names a fault the way the app records it, and says what to do. */
export function describeFault(r: CallRecord): string {
  const o = r.outcome;
  if (o.kind !== 'fault') return '';
  const limits = getLimits();
  switch (o.faultKind) {
    case 'not-plugin-error':
      return `${at(r)} threw ${thrownText(o.thrown, o.detail)}, which is not a host.PluginError: the app records plugin-fault reason ${o.reason} and counts it toward suspension. Report failures with throw host.PluginError(code, message), code one of ${PLUGIN_ERROR_CODES.join(', ')}.`;
    case 'bad-code': {
      const code = o.thrown?.code;
      return code === 'plugin-fault'
        ? `${at(r)} threw host.PluginError with code "plugin-fault": that code is the host's own, so the app records plugin-fault reason ${o.reason}. Use one of ${PLUGIN_ERROR_CODES.join(', ')}.`
        : `${at(r)} threw host.PluginError with the unknown code ${JSON.stringify(code ?? '')}: the app records plugin-fault reason ${o.reason}. Use one of ${PLUGIN_ERROR_CODES.join(', ')}.`;
    }
    case 'limit': {
      const why: Record<string, string> = {
        'cpu-limit': `used more than its CPU budget (${limits.watchdog.pluginCpuBudgetMs} ms)`,
        timeout: 'did not finish within its deadline',
        'memory-limit': `exceeded the heap limit (${limits.sandbox.pluginHeapLimitBytes} bytes)`,
        'output-limit': `returned a value over the bridge limits (${limits.sandbox.maxPluginValueBytes} bytes, depth ${limits.sandbox.maxPluginValueDepth}, ${limits.sandbox.maxPluginValueItems} array items)`,
      };
      return `${at(r)} ${why[o.reason] ?? `hit a limit (${o.reason})`}: the app stops it with plugin-fault reason ${o.reason}${o.detail === '' ? '' : ` (${o.detail})`}.`;
    }
    case 'invalid-output':
      return `${at(r)} returned a value the sandbox cannot pass on (${o.detail}): the app records plugin-fault reason invalid-output. Return plain JSON data: no getters, functions, cycles or undefined array holes.`;
    case 'missing-entry-point':
      return `${r.entry} is not exported by the bundle.`;
    case 'no-fixture':
      return `${at(r)} made a request that no fixture answers (see bundle.fixtures).`;
    default:
      return `${at(r)} failed in the runtime (${o.reason}${o.detail === '' ? '' : `: ${o.detail}`}).`;
  }
}

/**
 * The failures every capability shares: judges each call that a check of `error-taxonomy` owns (a thrown
 * non-PluginError, an unknown code, a mismatch with the error a scenario expects) and warns about what the app
 * discards. `records` are the calls of the capability.
 */
export function judgeErrors(records: readonly CallRecord[], f: Findings): void {
  for (const r of records) {
    const o = r.outcome;
    if (o.kind === 'fault' && (o.faultKind === 'not-plugin-error' || o.faultKind === 'bad-code')) f.failures.push(describeFault(r));
    if (o.kind === 'error') {
      if (o.origin === 'plugin' && o.reason !== undefined && !(PLUGIN_REASONS[o.code] ?? []).includes(o.reason)) {
        const kept = PLUGIN_REASONS[o.code] ?? [];
        f.warnings.push(
          `${at(r)}: reason "${o.reason}" on a ${o.code} error is dropped by the app (it keeps ${kept.length === 0 ? 'no reason' : kept.map((k) => `"${k}"`).join(', ')} for this code)`,
        );
      }
      if (o.code === 'rate-limited' && o.retryAfterGiven !== undefined) {
        const cap = getLimits().logs.maxPluginRetryAfterSeconds;
        if (o.retryAfterSeconds === undefined) {
          f.warnings.push(`${at(r)}: retryAfterSeconds ${String(o.retryAfterGiven)} is negative or not a finite number, so the app drops it and waits its default back-off`);
        } else if (o.retryAfterGiven > cap) {
          f.warnings.push(`${at(r)}: retryAfterSeconds ${String(o.retryAfterGiven)} is over the cap: the app waits ${cap} s at most`);
        }
      }
      for (const why of o.preparingDropped ?? []) f.warnings.push(`${at(r)}: ${why}`);
      if (o.preparing !== undefined) {
        const kept = [
          o.preparing.provider === undefined ? undefined : `provider "${o.preparing.provider}"`,
          o.preparing.progress === undefined ? undefined : `progress ${o.preparing.progress}`,
          o.preparing.stage === undefined ? undefined : `stage ${o.preparing.stage}`,
        ].filter((x) => x !== undefined);
        f.notes.push(`${at(r)}: the app shows the preparing detail ${kept.join(', ')}`);
      }
      if (o.retryAfterGiven !== undefined && o.code !== 'rate-limited') {
        f.warnings.push(`${at(r)}: retryAfterSeconds is only honoured on rate-limited errors; the app ignores it on ${o.code}`);
      }
    }
    if (r.expect !== undefined) judgeExpected(r, r.expect, f);
  }
}

function judgeExpected(r: CallRecord, expect: ExpectedError, f: Findings): void {
  const o = r.outcome;
  const want = `${expect.code}${expect.reason === undefined ? '' : ` with reason "${expect.reason}"`}`;
  if (o.kind === 'ok') {
    f.failures.push(`${at(r)} resolved with a result, but the scenario expects a ${want} error (check that the plugin's fixtures answer this call with a failure)`);
  } else if (o.kind === 'error') {
    const reason = o.origin === 'plugin' ? (PLUGIN_REASONS[o.code] ?? []).includes(o.reason ?? '') : true;
    const kept = o.reason !== undefined && reason ? o.reason : undefined;
    const retry = o.retryAfterSeconds;
    if (o.code !== expect.code) f.failures.push(`${at(r)} reported ${article(o.code)} ${o.code} error, but the scenario expects ${want}`);
    else if (expect.reason !== undefined && kept !== expect.reason) {
      f.failures.push(`${at(r)} reported ${o.code} with reason ${kept === undefined ? 'none (the app dropped it or it was absent)' : `"${kept}"`}, but the scenario expects "${expect.reason}"`);
    } else if (expect.retryAfterSeconds !== undefined && retry !== expect.retryAfterSeconds) {
      f.failures.push(`${at(r)} asked for a retry after ${retry === undefined ? 'no time' : `${retry} s`}, but the scenario expects ${expect.retryAfterSeconds} s`);
    } else {
      f.notes.push(`${at(r)} reported ${o.code} as the scenario expects`);
    }
  }
  // A fault is judged as a fault by the same check.
}

/** Faults of kind limit: what the `limits` check owns. */
export function judgeLimits(records: readonly CallRecord[], f: Findings): void {
  for (const r of records) {
    if (r.outcome.kind === 'fault' && r.outcome.faultKind === 'limit') f.failures.push(describeFault(r));
  }
}

/** Whether a record is a call that should have produced a result (not an error scenario). */
const expectsResult = (r: CallRecord): boolean => r.expect === undefined;

/**
 * The result-shape judgement of one call: a validator verdict (a rejection fails, each issue warns) or, when the
 * call produced no result, a failure unless another check already owns the fault.
 */
export function judgeResult<T>(r: CallRecord, f: Findings, validate: (value: unknown) => ContractResult<T> | undefined): ContractResult<T> | undefined {
  const o = r.outcome;
  if (!expectsResult(r)) return undefined;
  if (o.kind === 'ok') {
    const verdict = validate(o.value);
    if (verdict === undefined) return undefined;
    f.judged++;
    if (verdict.ok) {
      for (const i of verdict.issues) f.warnings.push(`${at(r)}: the app drops or cuts data: ${issueMessage(i)}`);
      if (verdict.omitted > 0) f.warnings.push(`${at(r)}: ${verdict.omitted} more issue(s) not listed`);
    } else {
      f.failures.push(`${at(r)}: the app rejects the result (${rejectionMessage(verdict.rejection)}): plugin-fault reason ${verdict.rejection.faultReason}`);
    }
    return verdict;
  }
  if (o.kind === 'error') {
    f.failures.push(
      `${at(r)} ended with ${article(o.code)} ${o.code} error${o.message === '' ? '' : ` ("${o.message}")`} instead of a result, so its result could not be checked: make the sample call succeed (fixtures, or the samples in conformance.json)`,
    );
  } else if (o.faultKind === 'invalid-output') {
    f.failures.push(describeFault(r));
  } else {
    f.skipped = true;
    f.notes.push(`${at(r)}: no result to check (${o.faultKind}); see the check that reports it`);
  }
  return undefined;
}
