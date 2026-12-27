// Shapes shared by the conformance suite: a check's result and the report of a run.
import type { MockRequestEntry } from '../harness/request-log.js';
import type { Capability } from '../manifest/parse.js';

/**
 * `pass`: nothing wrong (possibly with warnings), `fail`: the app would fault, reject or misbehave,
 * `skip`: nothing to judge because an earlier failure (reported by another check) stopped the sample call.
 */
export type CheckStatus = 'pass' | 'fail' | 'skip';

export interface CheckResult {
  /** Stable id, `<group>.<name>`: `search.error-taxonomy`. The group is a capability or `bundle`. */
  readonly id: string;
  /** The capability the check belongs to; undefined for the bundle-wide checks. */
  readonly capability?: Capability;
  /** One line: the rule the check holds the plugin to. */
  readonly description: string;
  readonly status: CheckStatus;
  /** What went wrong, or why the check was skipped, one line each, with what the author should do. */
  readonly details: readonly string[];
  /** Things the app tolerates but logs or drops (a field dropped, a reason the app discards). */
  readonly warnings: readonly string[];
  /**
   * Only on a failed check: the requests the plugin made in it, in order (request log entries of the mock host).
   * A capability's check holds those of the calls of that capability's entry points; a check of the whole bundle
   * holds every request of the run.
   */
  readonly requests?: readonly MockRequestEntry[];
}

export interface ConformanceReport {
  readonly format: 1;
  readonly plugin: { readonly id: string; readonly version: string };
  readonly capabilities: readonly Capability[];
  /** True when no check failed. */
  readonly ok: boolean;
  readonly summary: { readonly passed: number; readonly failed: number; readonly skipped: number; readonly warnings: number };
  readonly checks: readonly CheckResult[];
}
