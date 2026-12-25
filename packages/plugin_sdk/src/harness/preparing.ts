// The app's rules for the `preparing` detail of a still-preparing `getDownload` answer (host API 1.2;
// add-librivox-debrid design D15), mirrored from packages/golpo_plugin_host/lib/src/gateway/preparing_detail_rules.dart
// so the harness and the conformance suite show what the app would keep. Each member is kept only when it passes its
// rule and is dropped otherwise, with no error:
//
//   provider  trimmed; 1 to maxPreparingProviderChars UTF-16 units; one line with no C0/C1 control, line or
//             paragraph separator, bidi mark, embedding, override or isolate, zero-width character, BOM or lone
//             surrogate; unchanged by secret redaction; and equal to the `label` of an option of one of the plugin's
//             own `enum` settings
//   progress  a finite number from 0 to 1 (anything else is unknown, never clamped)
//   stage     'queued', 'fetching' or 'finalising'
//
// Only a `getDownload` answer of code `rate-limited` with a retry time may carry one, and only from a plugin that
// declares API 1.2 or later (the caller checks the entry point and the code).
import { parseApiVersion } from '../manifest/versions.js';
import { getLimits } from '../policy/limits.js';

/** What the app keeps of a preparing detail (the shape of `PreparingDetail` in types/host.d.ts). */
export interface PreparingDetail {
  readonly provider?: string;
  readonly progress?: number;
  readonly stage?: 'queued' | 'fetching' | 'finalising';
}

/** The stages the app knows. */
export const PREPARING_STAGES: readonly NonNullable<PreparingDetail['stage']>[] = ['queued', 'fetching', 'finalising'];

/** What the rules need to know about the plugin. */
export interface PreparingRules {
  /** The manifest's `apiVersion` as written (`1.2`). */
  readonly apiVersion: string;
  /** Every option label of the manifest's `enum` settings. */
  readonly enumOptionLabels: ReadonlySet<string>;
  /** The plugin's secret redaction: returns the text with secrets replaced. */
  readonly redact: (text: string) => string;
}

/** Why a member was dropped, for the conformance report. */
export interface PreparingVerdict {
  /** What the app keeps, or undefined when nothing passes. */
  readonly kept: PreparingDetail | undefined;
  /** One plain sentence per dropped member. */
  readonly dropped: readonly string[];
}

/** Whether `label` (already trimmed) has an allowed length and no character that could break a host sentence. */
export function isSafePreparingProvider(label: string, max = getLimits().logs.maxPreparingProviderChars): boolean {
  if (label.length === 0 || label.length > max) return false;
  for (let i = 0; i < label.length; i++) {
    const c = label.charCodeAt(i);
    if (c >= 0xd800 && c <= 0xdbff) {
      const next = i + 1 < label.length ? label.charCodeAt(i + 1) : 0;
      if (next < 0xdc00 || next > 0xdfff) return false;
      i++;
      continue;
    }
    if (c >= 0xdc00 && c <= 0xdfff) return false;
    if (forbidden(c)) return false;
  }
  return true;
}

function forbidden(c: number): boolean {
  return (
    c < 0x20 ||
    (c >= 0x7f && c <= 0x9f) ||
    c === 0x2028 ||
    c === 0x2029 ||
    (c >= 0x202a && c <= 0x202e) ||
    (c >= 0x2066 && c <= 0x2069) ||
    c === 0x200e ||
    c === 0x200f ||
    c === 0x061c ||
    (c >= 0x200b && c <= 0x200d) ||
    c === 0x2060 ||
    c === 0x180e ||
    c === 0xfeff
  );
}

/** Whether a plugin declaring `apiVersion` may send a preparing detail (API 1.2 or later of major 1). */
export function preparingAllowed(apiVersion: string): boolean {
  const v = parseApiVersion(apiVersion);
  return v !== undefined && v.major === 1n && v.minor >= 2n;
}

/** What the app keeps of `raw` (the plugin's `preparing` option) and why the rest was dropped. */
export function judgePreparingDetail(raw: unknown, rules: PreparingRules): PreparingVerdict {
  if (raw === undefined || raw === null || typeof raw !== 'object' || Array.isArray(raw)) return { kept: undefined, dropped: [] };
  if (!preparingAllowed(rules.apiVersion)) {
    return { kept: undefined, dropped: [`preparing is dropped: it was added in API 1.2 and this plugin declares API ${rules.apiVersion}`] };
  }
  const r = raw as Record<string, unknown>;
  const dropped: string[] = [];
  const detail: { provider?: string; progress?: number; stage?: PreparingDetail['stage'] } = {};
  if (r['provider'] !== undefined) {
    const p = r['provider'];
    const label = typeof p === 'string' ? p.trim() : undefined;
    if (label === undefined) dropped.push('preparing.provider is not a string');
    else if (!isSafePreparingProvider(label)) {
      dropped.push(
        `preparing.provider must be 1 to ${getLimits().logs.maxPreparingProviderChars} characters on one line with no control, bidi or zero-width character`,
      );
    } else if (rules.redact(label) !== label) dropped.push('preparing.provider contains a secret');
    else if (!rules.enumOptionLabels.has(label)) dropped.push(`preparing.provider "${label}" is not the label of an option of one of the manifest's enum settings`);
    else detail.provider = label;
  }
  if (r['progress'] !== undefined) {
    const n = r['progress'];
    if (typeof n === 'number' && Number.isFinite(n) && n >= 0 && n <= 1) detail.progress = n;
    else dropped.push(`preparing.progress ${String(n)} is not a number from 0 to 1, so the app shows no percent`);
  }
  if (r['stage'] !== undefined) {
    const s = r['stage'];
    if (typeof s === 'string' && (PREPARING_STAGES as readonly string[]).includes(s)) detail.stage = s as PreparingDetail['stage'];
    else dropped.push(`preparing.stage ${JSON.stringify(s)} is not one of ${PREPARING_STAGES.join(', ')}`);
  }
  const kept = Object.keys(detail).length === 0 ? undefined : (detail as PreparingDetail);
  return { kept, dropped };
}
