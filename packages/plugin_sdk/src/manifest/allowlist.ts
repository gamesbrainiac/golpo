// The plugin network allowlist, ported from
// packages/golpo_core/lib/src/plugins/domain_allowlist.dart (see its header
// for the grammar): entries are bare host names, exact or a single-level
// wildcard `*.host`, normalised with `normalizeHostName`, never an IP
// literal, a local or special-use name, a single label or a public suffix.
// Since API 1.3 `*` alone means any public website.
//
// `validateAllowlist` is the manifest rule (`permissions.network`, and with
// `wildcards: false` the shared grammar of `permissions.signIn`); `parse`,
// `allowsHost` and `allowsUrl` are the matching side that the vectors also pin
// and that the mock host (1.13) will reuse.
import { getLimits } from '../policy/limits.js';
import { clip, makeError, type PackageError } from './errors.js';
import { looksLikeIpLiteral, normalizeHostName } from './host-name.js';
import { isPublicSuffix } from './public-suffix.js';
import type { ApiVersion } from './versions.js';

/**
 * Top-level labels that never name a public Internet host (RFC 6761, 6762,
 * 7686, 9476, `arpa`, `internal`, and names common on private networks).
 * `test` is deliberately allowed: the mock store of the reference plugins
 * lives under it.
 */
export const SPECIAL_USE_NAMES: ReadonlySet<string> = new Set([
  'alt',
  'arpa',
  'corp',
  'home',
  'internal',
  'intranet',
  'invalid',
  'lan',
  'local',
  'localdomain',
  'localhost',
  'onion',
]);

/** The entry of `permissions.network` that means any public website (API 1.3). */
export const ANY_HOST = '*';

/** Whether a plugin declaring this API version may use `ANY_HOST`. */
export function anyHostSupported(v: ApiVersion): boolean {
  return v.major > 1n || (v.major === 1n && v.minor >= 3n);
}

/**
 * Whether the already normalised host has the shape of a public name: at least two labels and no special-use top
 * level (an IP literal has no normal form). `ANY_HOST` checks this itself, as no named entry does it for it.
 */
export function isPublicLookingHost(normalizedHost: string): boolean {
  const labels = normalizedHost.split('.');
  return labels.length >= 2 && !SPECIAL_USE_NAMES.has(labels[labels.length - 1] as string);
}

/** Why a network permission entry was rejected (the app's `DomainPatternProblem`, in kebab case). */
export const PATTERN_PROBLEMS = {
  empty: 'is empty',
  'not-host-name': 'must be a host name only, without scheme, port, path, query, userinfo, escapes or spaces',
  'ip-literal': 'is an IP address; declare a host name',
  'local-name': 'is a local or special-use name, not a public host',
  'single-label': 'is a single-label name, not a public host',
  'public-suffix': 'is a public suffix shared by many owners; declare a host under it',
  'wildcard-on-public-suffix': 'is a wildcard on a public suffix, which would cover hosts of many owners',
  'bad-wildcard': 'may use * only as a whole leading label, as in *.example.org, or alone for any public website',
  'any-host-needs-newer-api': '(any public website) needs apiVersion 1.3 or later',
  'invalid-host-name': 'is not a valid host name',
  duplicate: 'is declared more than once',
} as const;

export type PatternProblem = keyof typeof PATTERN_PROBLEMS;

/** A rejected network permission entry. */
export class DomainPatternError extends Error {
  override readonly name = 'DomainPatternError';
  constructor(
    readonly pattern: string,
    readonly problem: PatternProblem,
  ) {
    super(`"${pattern}" ${PATTERN_PROBLEMS[problem]}`);
  }
}

/** Anything that belongs to another URL part, or escapes and whitespace. */
const NOT_HOST_NAME = /[\s/\\:@?#%[\]]/;

/** One validated allowlist entry. */
export class DomainPattern {
  private constructor(
    /** The normalised host: the whole pattern for an exact entry, the part after `*.` for a wildcard. */
    readonly host: string,
    readonly isWildcard: boolean,
    /** The entry `*`: any public website; `host` is then empty. */
    readonly isAnyHost: boolean = false,
  ) {}

  /** Parses an entry, throwing DomainPatternError when it is not acceptable. `*` alone needs `allowAnyHost`. */
  static parse(text: string, allowAnyHost = false): DomainPattern {
    if (allowAnyHost && text === ANY_HOST) return new DomainPattern('', false, true);
    const fail = (problem: PatternProblem): never => {
      throw new DomainPatternError(text, problem);
    };
    if (text === '') return fail('empty');
    const isWildcard = text.startsWith('*.');
    const rest = isWildcard ? text.substring(2) : text;
    if (looksLikeIpLiteral(rest)) return fail('ip-literal');
    if (NOT_HOST_NAME.test(rest)) return fail('not-host-name');
    if (rest.includes('*')) return fail('bad-wildcard');
    const host = normalizeHostName(rest);
    if (host === undefined) return fail('invalid-host-name');
    const labels = host.split('.');
    if (SPECIAL_USE_NAMES.has(labels[labels.length - 1] as string)) return fail('local-name');
    if (isPublicSuffix(host)) {
      return fail(isWildcard ? 'wildcard-on-public-suffix' : labels.length === 1 ? 'single-label' : 'public-suffix');
    }
    return new DomainPattern(host, isWildcard);
  }

  /**
   * Whether the already normalised host is covered; a wildcard covers exactly one more label, `*` every public
   * looking name except those under `.test`.
   */
  matches(normalizedHost: string): boolean {
    if (this.isAnyHost) return isPublicLookingHost(normalizedHost) && !normalizedHost.endsWith('.test');
    if (!this.isWildcard) return normalizedHost === this.host;
    const suffix = `.${this.host}`;
    if (!normalizedHost.endsWith(suffix)) return false;
    const label = normalizedHost.substring(0, normalizedHost.length - suffix.length);
    return label !== '' && !label.includes('.');
  }

  equals(other: DomainPattern): boolean {
    return other.toString() === this.toString();
  }

  /** The normalised pattern as it is recorded and shown. */
  toString(): string {
    if (this.isAnyHost) return ANY_HOST;
    return this.isWildcard ? `*.${this.host}` : this.host;
  }
}

/** Tries to parse an entry; undefined when it is not acceptable. */
export function tryParsePattern(text: string, allowAnyHost = false): DomainPattern | undefined {
  try {
    return DomainPattern.parse(text, allowAnyHost);
  } catch (e) {
    if (e instanceof DomainPatternError) return undefined;
    throw e;
  }
}

/** The most entries `permissions.network` may declare. */
export function maxNetworkPatterns(): number {
  return getLimits().manifest.maxNetworkPatterns;
}

/**
 * Every problem with the entries as `manifest.invalid-permission` errors,
 * named by field path `field[i]` and the entry as written. A list longer than
 * `max` is one more error on `field` itself (problem `too-many`). `*` is
 * accepted when `apiVersion` allows it.
 */
export function validateAllowlist(
  patterns: readonly string[],
  field = 'permissions.network',
  max: number = maxNetworkPatterns(),
  apiVersion?: ApiVersion,
): PackageError[] {
  const errors: PackageError[] = [];
  if (patterns.length > max) {
    errors.push(
      makeError('manifest.invalid-permission', {
        field,
        problem: 'too-many',
        detail: `at most ${max} network permissions are allowed`,
      }),
    );
  }
  const allowAnyHost = apiVersion !== undefined && anyHostSupported(apiVersion);
  const seen: DomainPattern[] = [];
  patterns.forEach((text, i) => {
    let problem: PatternProblem | undefined;
    try {
      const parsed = DomainPattern.parse(text, allowAnyHost);
      if (seen.some((p) => p.equals(parsed))) problem = 'duplicate';
      else seen.push(parsed);
    } catch (e) {
      if (!(e instanceof DomainPatternError)) throw e;
      problem = apiVersion !== undefined && text === ANY_HOST ? 'any-host-needs-newer-api' : e.problem;
    }
    if (problem !== undefined) {
      errors.push(
        makeError('manifest.invalid-permission', {
          field: `${field}[${i}]`,
          value: clip(text),
          problem,
          detail: `"${clip(text)}" ${PATTERN_PROBLEMS[problem]}`,
        }),
      );
    }
  });
  return errors;
}

/** Whether the URL text contains a backslash, whitespace or a control character (parsers disagree about them). */
function isAmbiguousUrlText(url: string): boolean {
  for (let i = 0; i < url.length; i++) {
    const c = url.charCodeAt(i);
    if (c === 0x5c || c <= 0x20 || c === 0x7f) return true;
  }
  return /\s/.test(url);
}

/** Percent-decodes once as strict UTF-8 (Dart `Uri.decodeComponent`); undefined when malformed. */
function decodeComponent(text: string): string | undefined {
  if (!text.includes('%')) return text;
  const bytes: number[] = [];
  const encoder = new TextEncoder();
  for (let i = 0; i < text.length; ) {
    if (text[i] === '%') {
      const hex = text.substring(i + 1, i + 3);
      if (!/^[0-9a-fA-F]{2}$/.test(hex)) return undefined;
      bytes.push(parseInt(hex, 16));
      i += 3;
    } else {
      const cp = text.codePointAt(i) as number;
      const ch = String.fromCodePoint(cp);
      bytes.push(...encoder.encode(ch));
      i += ch.length;
    }
  }
  try {
    return new TextDecoder('utf-8', { fatal: true, ignoreBOM: true }).decode(Uint8Array.from(bytes));
  } catch {
    return undefined;
  }
}

/**
 * The host of a URL that may be fetched by scheme, authority, userinfo and
 * port alone: `https`, an authority, no userinfo, port absent or 443 (any
 * spelling), the host percent-decoded once. Mirrors what the app derives with
 * Dart's `Uri.tryParse` and `checkedUri`; undefined when the URL is refused.
 */
export function checkedUrlHost(url: string): string | undefined {
  if (isAmbiguousUrlText(url)) return undefined;
  const scheme = /^([A-Za-z][A-Za-z0-9+.-]*):/.exec(url);
  if (scheme === null || (scheme[1] as string).toLowerCase() !== 'https') return undefined;
  const afterScheme = url.substring(scheme[0].length);
  if (!afterScheme.startsWith('//')) return undefined;
  const authorityEnd = afterScheme.substring(2).search(/[/?#]/);
  const authority = authorityEnd < 0 ? afterScheme.substring(2) : afterScheme.substring(2, 2 + authorityEnd);
  const at = authority.lastIndexOf('@');
  if (at > 0) return undefined; // non-empty userinfo; an empty one (`https://@host`) is accepted, as in Dart
  const hostPort = authority.substring(at + 1);
  if (hostPort.startsWith('[')) return undefined;
  const colon = hostPort.lastIndexOf(':');
  let host = hostPort;
  if (colon >= 0) {
    host = hostPort.substring(0, colon);
    const port = hostPort.substring(colon + 1);
    if (port !== '') {
      if (!/^[0-9]+$/.test(port)) return undefined;
      if (Number(port) !== 443) return undefined;
    }
  }
  return decodeComponent(host);
}

/** The hosts a plugin may reach. */
export class DomainAllowlist {
  private constructor(private readonly entries: readonly DomainPattern[]) {}

  /** Builds the allowlist from manifest entries; throws for the first bad entry or for too many. `*` needs `allowAnyHost`. */
  static parse(patterns: readonly string[], allowAnyHost = false, max: number = maxNetworkPatterns()): DomainAllowlist {
    if (patterns.length > max) throw new RangeError(`at most ${max} network permissions are allowed`);
    const parsed: DomainPattern[] = [];
    for (const text of patterns) {
      const p = DomainPattern.parse(text, allowAnyHost);
      if (parsed.some((q) => q.equals(p))) throw new DomainPatternError(text, 'duplicate');
      parsed.push(p);
    }
    return new DomainAllowlist(parsed);
  }

  /** The normalised entries, in declaration order. */
  get patterns(): string[] {
    return this.entries.map((p) => p.toString());
  }

  /** Whether the host (any case, Unicode or A-labels, one optional trailing dot) is allowed. */
  allowsHost(host: string): boolean {
    const normalized = normalizeHostName(host);
    return normalized !== undefined && this.entries.some((p) => p.matches(normalized));
  }

  /**
   * Whether the URL may be fetched: `https`, an authority without userinfo,
   * port 443 and an allowed host. Text with a backslash, whitespace or a
   * control character is refused before parsing.
   */
  allowsUrl(url: string): boolean {
    const host = checkedUrlHost(url);
    return host !== undefined && this.allowsHost(host);
  }
}
