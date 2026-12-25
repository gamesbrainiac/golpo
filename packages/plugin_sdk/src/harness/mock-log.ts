// The mock host's `host.log` (task REF-113): the entries a plugin writes, as
// the app records them, captured for the test author.
//
// The engine's shim already applies its own bounds and reports them as flags
// (a message cut short, fields dropped, an entry it could not record); this
// module turns an entry into the app's log line exactly as the app's worker
// does (packages/golpo_plugin_host/lib/src/runtime/plugin_worker.dart `_log`):
//
//   - a non-string message is written as JSON, a missing one as '';
//   - `fields` must be an object whose JSON is at most maxLogFieldsChars,
//     otherwise they are dropped and the message gets " [fields omitted]";
//   - a message over maxLogMessageChars (or cut by the shim) is cut to one
//     less and ends in an ellipsis;
//   - at most maxLogEntriesPerCall entries per call; the rest are counted and
//     reported in one host warning, "<n> log entries were dropped (at most
//     200 per call)".
//
// Secrets are redacted before an entry is kept (the app's SecretRegistry):
// values the plugin wrote to or read from host.secureStorage, the
// Authorization and Cookie headers it sent with host.fetch, and secrets the
// test declares. The app's pattern-based redaction of logs (redaction.dart:
// token-like parameters and JSON members by name) is not reproduced: only
// registered secrets are removed here. The capture keeps the newest
// maxLogEntriesPerPlugin entries, as the app's log store does.
import { getLimits, type Limits } from '../policy/limits.js';
import type { Clock } from './clock.js';
import { QJS } from './engine-constants.g.js';
import type { HarnessLogEntry } from './engine.js';
import { hostJsonText } from './host-json.js';
import { Redactor } from './redact.js';

export type LogLevel = 'debug' | 'info' | 'warn' | 'error';

/** One captured log entry, secrets already removed. */
export interface MockLogEntry {
  readonly level: LogLevel;
  readonly message: string;
  readonly fields?: Readonly<Record<string, unknown>>;
  /** The call it belongs to (0: the bundle load). */
  readonly callId: number;
  /** The mock clock's time when the host received it (epoch milliseconds). */
  readonly time: number;
  /** True for an entry the host wrote itself (the dropped-entries warning). */
  readonly fromHost: boolean;
}

/** At most `max` UTF-16 units of `s`, never ending inside a surrogate pair. */
function prefix(s: string, max: number): string {
  if (s.length <= max) return s;
  let n = max;
  const last = s.charCodeAt(n - 1);
  if (last >= 0xd800 && last <= 0xdbff) n--;
  return s.substring(0, n);
}

function isPlainObject(v: unknown): v is Record<string, unknown> {
  return typeof v === 'object' && v !== null && !Array.isArray(v);
}

/** The captured `host.log` of one mock host. */
export class MockLog {
  private readonly limits: Limits;
  private readonly clock: Clock;
  private readonly redactor: Redactor;
  private readonly onEntry: ((entry: MockLogEntry) => void) | undefined;
  private readonly kept: MockLogEntry[] = [];
  private readonly perCall = new Map<number, { count: number; dropped: number; warning?: number }>();

  constructor(options: { clock: Clock; limits?: Limits; secrets?: readonly string[]; onEntry?: (entry: MockLogEntry) => void }) {
    this.limits = options.limits ?? getLimits();
    this.clock = options.clock;
    this.redactor = new Redactor(options.secrets ?? []);
    this.onEntry = options.onEntry;
  }

  /** Every kept entry, oldest first. */
  get entries(): readonly MockLogEntry[] {
    return [...this.kept];
  }

  /** The kept entries as `[level] message` lines (fields as JSON after the message). */
  lines(): string[] {
    return this.kept.map((e) => `[${e.level}] ${e.message}${e.fields === undefined ? '' : ` ${JSON.stringify(e.fields)}`}`);
  }

  /** Registers a secret: it never appears in an entry kept from now on. */
  addSecret(value: string): void {
    this.redactor.note(value);
  }

  /** `text` with every registered secret replaced, as the app's redaction of plugin text. */
  redactText(text: string): string {
    return this.redactor.scrub(text);
  }

  /** Registers the parts of a credential header (`Authorization`, `Cookie`) as secrets. */
  addSecretHeader(name: string, value: string): void {
    this.redactor.noteHeader(name, value);
  }

  /** `HarnessEngineOptions.onLog`. */
  readonly onLog = (raw: HarnessLogEntry): void => {
    const call = this.perCall.get(raw.callId) ?? { count: 0, dropped: 0 };
    this.perCall.set(raw.callId, call);
    if (call.count >= this.limits.logs.maxLogEntriesPerCall) {
      this.dropped(raw.callId, 1);
      return;
    }
    call.count++;
    const { maxLogFieldsChars, maxLogMessageChars } = this.limits.logs;
    const [first, second] = raw.args;
    let message: string;
    if ((raw.flags & QJS.HOST_FLAG_REFUSED) !== 0) message = '[the log message could not be recorded]';
    else if (first === null || first === undefined) message = '';
    else if (typeof first === 'string') message = first;
    else message = hostJsonText(first);
    let fields: Record<string, unknown> | undefined;
    let fieldsDropped = (raw.flags & QJS.HOST_FLAG_FIELDS_DROPPED) !== 0;
    if (raw.args.length > 1) {
      if (isPlainObject(second)) {
        if (hostJsonText(second).length <= maxLogFieldsChars) fields = second;
        else fieldsDropped = true;
      } else if (second !== null && second !== undefined) {
        fieldsDropped = true;
      }
    }
    if (fieldsDropped) message = `${message} [fields omitted]`;
    if ((raw.flags & QJS.HOST_FLAG_TRUNCATED) !== 0 || message.length > maxLogMessageChars) {
      message = `${prefix(message, maxLogMessageChars - 1)}…`;
    }
    this.keep({
      level: raw.member.substring('log.'.length) as LogLevel,
      message: this.redactor.scrub(message),
      ...(fields === undefined ? {} : { fields: this.redactor.scrubJson(fields) as Record<string, unknown> }),
      callId: raw.callId,
      time: this.clock.now(),
      fromHost: false,
    });
  };

  /** `HarnessEngineOptions.onLogsDropped`: entries the shim could not queue. */
  readonly onLogsDropped = (count: number, callId: number): void => {
    this.dropped(callId, count);
  };

  private dropped(callId: number, count: number): void {
    const call = this.perCall.get(callId) ?? { count: 0, dropped: 0 };
    this.perCall.set(callId, call);
    call.dropped += count;
    const entry: MockLogEntry = {
      level: 'warn',
      message: `${call.dropped} log entries were dropped (at most ${this.limits.logs.maxLogEntriesPerCall} per call)`,
      callId,
      time: this.clock.now(),
      fromHost: true,
    };
    // One warning per call, kept up to date, where the first entry was dropped.
    const at = call.warning === undefined ? -1 : this.kept.findIndex((e) => e.callId === callId && e.fromHost);
    if (at >= 0) this.kept[at] = entry;
    else {
      call.warning = 1;
      this.keep(entry);
    }
  }

  private keep(entry: MockLogEntry): void {
    this.kept.push(entry);
    const max = this.limits.logs.maxLogEntriesPerPlugin;
    if (this.kept.length > max) this.kept.splice(0, this.kept.length - max);
    this.onEntry?.(entry);
  }

  /** Forgets every entry. */
  clear(): void {
    this.kept.length = 0;
    this.perCall.clear();
  }
}
