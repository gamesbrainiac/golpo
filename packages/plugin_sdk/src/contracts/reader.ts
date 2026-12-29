// Typed, never-throwing field readers over a plugin's JSON result, ported from
// packages/golpo_core/lib/src/plugins/contracts/contract_reader.dart. Everything treats the
// input as hostile: only the keys a contract names are read, extra keys are ignored, `null` is absent.
import type { DomainAllowlist } from '../manifest/allowlist.js';
import { getLimits } from '../policy/limits.js';
import { type ContractAccepted, type ContractIssue, type ContractReason, type IssueKind } from './result.js';
import { readDisplayText, isValidOpaqueId, type TextShape } from './text.js';
import { checkContractUrl } from './url.js';

/** What the validators need besides the JSON. */
export interface ContractContext {
  /** The plugin's network allowlist (sample and file URLs must match it). */
  readonly allowlist: DomainAllowlist;
  /** The host clock in milliseconds, for the future-timestamp check of progress entries; without it that check is skipped. */
  readonly now?: number;
  /** A cover URL must only be HTTPS; set this to also require the allowlist. */
  readonly coverUrlsMustBeAllowlisted?: boolean;
  /** Whether the plugin declares API 1.4 or later (`itemTagsAllowed`); without it the `tags` of an item are dropped. */
  readonly itemTagsAllowed?: boolean;
}

/** Collects the issues of one result, capped at `maxReportedIssues`. */
export class IssueLog {
  private readonly list: ContractIssue[] = [];
  private omitted = 0;

  add(issue: ContractIssue): void {
    if (this.list.length < getLimits().contracts.maxReportedIssues) this.list.push(issue);
    else this.omitted++;
  }

  addAll(issues: readonly ContractIssue[]): void {
    for (const i of issues) this.add(i);
  }

  accept<T>(value: T): ContractAccepted<T> {
    return { ok: true, value, issues: [...this.list], omitted: this.omitted };
  }
}

export type JsonObject = Readonly<Record<string, unknown>>;

/** `json` as an object, or undefined when it is not one (arrays and null are not). */
export function asJsonObject(json: unknown): JsonObject | undefined {
  return typeof json === 'object' && json !== null && !Array.isArray(json) ? (json as JsonObject) : undefined;
}

/** `value` as an exact integer within +-(2^53 - 1), otherwise undefined. */
export function asExactInteger(value: unknown): number | undefined {
  if (typeof value !== 'number' || !Number.isFinite(value) || !Number.isInteger(value)) return undefined;
  return Math.abs(value) <= getLimits().contracts.maxSafeInteger ? value : undefined;
}

const own = (map: JsonObject, key: string): unknown => (Object.hasOwn(map, key) ? map[key] : undefined);

const issue = (kind: IssueKind, path: string, reason: ContractReason, index: number | undefined): ContractIssue =>
  index === undefined ? { kind, path, reason } : { kind, path, reason, index };

/**
 * Reads fields of one JSON object. Optional reads that find something invalid record a field issue in
 * `issues` and return undefined. Required reads record the first failure in `fatal` and return undefined;
 * the caller then drops the item (or rejects the result) and discards `issues`.
 */
export class ObjectReader {
  readonly issues: ContractIssue[] = [];
  /** The first required-field failure, as an issue of kind item-dropped. */
  fatal: ContractIssue | undefined;

  private constructor(
    private readonly map: JsonObject,
    readonly path: string,
    readonly index: number | undefined,
  ) {}

  /** A reader for `json` at `path`, or undefined when it is not an object. */
  static of(json: unknown, path: string, index?: number): ObjectReader | undefined {
    const map = asJsonObject(json);
    return map === undefined ? undefined : new ObjectReader(map, path, index);
  }

  fieldPath(key: string): string {
    return this.path === '' ? key : `${this.path}.${key}`;
  }

  /** The raw value under `key`; `null` counts as absent (undefined). */
  raw(key: string): unknown {
    const v = own(this.map, key);
    return v === null ? undefined : v;
  }

  /** Records a field issue under `key`. */
  dropField(key: string, reason: ContractReason): void {
    this.issues.push(issue('field-dropped', this.fieldPath(key), reason, this.index));
  }

  /** Marks the item unusable because of `key`. */
  failField(key: string, reason: ContractReason): void {
    this.fatal ??= issue('item-dropped', this.fieldPath(key), reason, this.index);
  }

  private problem(key: string, reason: ContractReason, required: boolean): undefined {
    if (required) this.failField(key, reason);
    else this.dropField(key, reason);
    return undefined;
  }

  /** A required or optional display string. */
  text(key: string, options: { maxLength: number; required?: boolean; shape?: TextShape; truncate?: boolean }): string | undefined {
    const required = options.required === true;
    const v = this.raw(key);
    if (v === undefined) return required ? this.problem(key, 'missing-field', true) : undefined;
    if (typeof v !== 'string') return this.problem(key, 'wrong-type', required);
    const out = readDisplayText(v, options);
    if (out.text !== undefined) {
      if (out.truncated) this.issues.push(issue('truncated', this.fieldPath(key), 'truncated', this.index));
      return out.text;
    }
    return this.problem(key, out.tooLong ? 'too-long' : 'empty', required);
  }

  /** An opaque id: unchanged by sanitising, bounded. */
  id(key: string, required = true): string | undefined {
    const v = this.raw(key);
    if (v === undefined) return required ? this.problem(key, 'missing-field', true) : undefined;
    if (typeof v === 'string' && isValidOpaqueId(v)) return v;
    return this.problem(key, typeof v === 'string' ? 'invalid-id' : 'wrong-type', required);
  }

  /** A JSON number as an exact integer in `min`..`max`. */
  integer(key: string, options: { min?: number; max?: number; required?: boolean } = {}): number | undefined {
    const { min = 0, max = getLimits().contracts.maxSafeInteger, required = false } = options;
    const v = this.raw(key);
    if (v === undefined) return required ? this.problem(key, 'missing-field', true) : undefined;
    if (typeof v !== 'number') return this.problem(key, 'wrong-type', required);
    const n = asExactInteger(v);
    if (n === undefined || n < min || n > max) return this.problem(key, 'out-of-range', required);
    return n;
  }

  /** A finite JSON number in `min`..`max`. */
  number(key: string, options: { min: number; max: number; required?: boolean }): number | undefined {
    const required = options.required === true;
    const v = this.raw(key);
    if (v === undefined) return required ? this.problem(key, 'missing-field', true) : undefined;
    if (typeof v !== 'number') return this.problem(key, 'wrong-type', required);
    if (!Number.isFinite(v) || v < options.min || v > options.max) return this.problem(key, 'out-of-range', required);
    return v;
  }

  boolean(key: string, required = false): boolean | undefined {
    const v = this.raw(key);
    if (typeof v === 'boolean') return v;
    if (v === undefined) return required ? this.problem(key, 'missing-field', true) : undefined;
    return this.problem(key, 'wrong-type', required);
  }

  /** A URL per `checkContractUrl`; no `allowlist` means the cover rule. */
  url(key: string, options: { allowlist?: DomainAllowlist | undefined; required?: boolean } = {}): string | undefined {
    const required = options.required === true;
    const v = this.raw(key);
    if (v === undefined) return required ? this.problem(key, 'missing-field', true) : undefined;
    if (typeof v !== 'string') return this.problem(key, 'wrong-type', required);
    const out = checkContractUrl(v, options.allowlist);
    if (out.url !== undefined) return out.url;
    return this.problem(key, out.reason, required);
  }

  /** A list value, or undefined when absent or not a list (a field issue, or `fatal` when required). */
  list(key: string, required = false): unknown[] | undefined {
    const v = this.raw(key);
    if (Array.isArray(v)) return v;
    if (v === undefined) return required ? this.problem(key, 'missing-field', true) : undefined;
    return this.problem(key, 'not-a-list', required);
  }
}
