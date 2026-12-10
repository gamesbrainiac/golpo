// Secret redaction for recorded fixtures (task REF-112). Record mode writes
// files that are committed to version control, so nothing that grants access
// may reach them. What is redacted:
//
//   headers         authorization, proxy-authorization, cookie, set-cookie,
//                   set-cookie2, x-api-key, api-key, x-auth-token,
//                   x-access-token, x-csrf-token, x-xsrf-token, and any name
//                   containing token, secret, password, api-key or credential
//   query/form      names `key`, `sig`, `sid` (parameters only: `key` is ordinary
//   parameters      data in a JSON record), `token`, `signature`, `code_verifier`,
//                   or normalised (lower case, no `-`/`_`) names that are or end
//                   with accesstoken, refreshtoken, idtoken, token, secret,
//                   password, passwd, apikey, authorization, cookie, signature,
//                   credential, sessionid
//   JSON fields     the same name rule, at any depth, in request and response
//   declared        values the author names (`secrets`), in every place, also in
//                   their base64 and URL-encoded forms
//   implicit        values taken from the above (the bearer token, cookie
//                   values, redacted parameters and fields) are scrubbed from
//                   every other place too, so a server that echoes a token back
//                   does not leak it
//
// The placeholder is `[REDACTED]`. Replay treats it as "present, any value"
// (mock-fetch.ts), so a redacted fixture still matches.
import { Buffer } from 'node:buffer';

/** The placeholder written instead of a secret. */
export const REDACTED = '[REDACTED]';

/** Implicit secrets shorter than this are not scrubbed from other places (`1` would mangle everything). */
const MIN_IMPLICIT_LENGTH = 6;

const SECRET_HEADERS: ReadonlySet<string> = new Set([
  'authorization',
  'proxy-authorization',
  'cookie',
  'set-cookie',
  'set-cookie2',
  'x-api-key',
  'api-key',
  'apikey',
  'x-auth-token',
  'x-access-token',
  'x-csrf-token',
  'x-xsrf-token',
]);

const SECRET_HEADER_PATTERN = /token|secret|password|api[-_]?key|credential/i;

const SECRET_NAMES: ReadonlySet<string> = new Set(['token', 'signature', 'codeverifier', 'sessionid']);

/** Names that are secrets as URL or form parameters but are ordinary data as JSON fields (Open Library records have a `key`). */
const PARAMETER_ONLY_NAMES: ReadonlySet<string> = new Set(['key', 'sig', 'sid']);

const SECRET_NAME_SUFFIX = /(token|secret|password|passwd|apikey|authorization|cookie|signature|credential)$/;

/** Whether a header name (any case) carries credentials. */
export function isSecretHeader(name: string): boolean {
  const lower = name.toLowerCase();
  return SECRET_HEADERS.has(lower) || SECRET_HEADER_PATTERN.test(lower);
}

/** Whether a query parameter, form field (`parameter`) or JSON field name carries credentials. */
export function isSecretName(name: string, parameter = false): boolean {
  const normal = name.toLowerCase().replace(/[-_]/g, '');
  return SECRET_NAMES.has(normal) || SECRET_NAME_SUFFIX.test(normal) || (parameter && PARAMETER_ONLY_NAMES.has(normal));
}

/** Every spelling of a secret that must not appear in output: raw, base64, URL-encoded, form-encoded. */
export function secretForms(secret: string): string[] {
  const bytes = Buffer.from(secret, 'utf8');
  const base64 = bytes.toString('base64');
  const forms = new Set<string>([
    secret,
    base64,
    base64.replace(/=+$/, ''),
    bytes.toString('base64url'),
    encodeURIComponent(secret),
    encodeURI(secret),
    encodeURIComponent(secret).replace(/%20/g, '+'),
  ]);
  return [...forms].filter((f) => f !== '').sort((a, b) => b.length - a.length || (a < b ? -1 : 1));
}

/** Collects secrets and scrubs them from text and JSON values. */
export class Redactor {
  private readonly declared: Set<string>;
  private readonly implicit = new Set<string>();
  private pattern: RegExp | undefined;

  constructor(declared: readonly string[] = []) {
    this.declared = new Set(declared.filter((s) => s !== ''));
  }

  /** Notes a secret found while redacting (ignored when too short to scrub safely). */
  note(value: string): void {
    if (value.length >= MIN_IMPLICIT_LENGTH && !this.implicit.has(value)) {
      this.implicit.add(value);
      this.pattern = undefined;
    }
  }

  /** Notes the useful parts of a credential header value (`Bearer x`, `Basic base64`, cookie pairs). */
  noteHeader(name: string, value: string): void {
    const lower = name.toLowerCase();
    this.note(value);
    if (lower === 'cookie') {
      for (const pair of value.split(';')) {
        const eq = pair.indexOf('=');
        if (eq > 0) this.note(pair.substring(eq + 1).trim());
      }
    } else if (lower === 'set-cookie' || lower === 'set-cookie2') {
      const first = value.split(';')[0] ?? '';
      const eq = first.indexOf('=');
      if (eq > 0) this.note(first.substring(eq + 1).trim());
    } else {
      const space = value.indexOf(' ');
      if (space > 0) {
        const credential = value.substring(space + 1).trim();
        this.note(credential);
        if (/^basic$/i.test(value.substring(0, space))) {
          const decoded = Buffer.from(credential, 'base64').toString('utf8');
          this.note(decoded);
          const colon = decoded.indexOf(':');
          if (colon >= 0) this.note(decoded.substring(colon + 1));
        }
      }
    }
  }

  private regex(): RegExp | undefined {
    if (this.pattern !== undefined) return this.pattern;
    const all = new Set<string>();
    for (const secret of [...this.declared, ...this.implicit]) for (const form of secretForms(secret)) all.add(form);
    if (all.size === 0) return undefined;
    const sorted = [...all].sort((a, b) => b.length - a.length || (a < b ? -1 : 1));
    this.pattern = new RegExp(sorted.map((s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('|'), 'g');
    return this.pattern;
  }

  /** `text` with every known secret (in any spelling) replaced by the placeholder. */
  scrub(text: string): string {
    const re = this.regex();
    return re === undefined ? text : text.replace(re, REDACTED);
  }

  /** Redacts a JSON value: secret-named fields at any depth, then known secrets in every string and key. */
  redactJson(value: unknown): unknown {
    const walk = (v: unknown): unknown => {
      if (Array.isArray(v)) return v.map(walk);
      if (typeof v === 'object' && v !== null) {
        const out: Record<string, unknown> = {};
        for (const [k, item] of Object.entries(v)) {
          if (isSecretName(k)) {
            if (typeof item === 'string') this.note(item);
            out[k] = REDACTED;
          } else {
            out[k] = walk(item);
          }
        }
        return out;
      }
      return v;
    };
    return walk(value);
  }

  /** Scrubs known secrets from every string and key of a JSON value. */
  scrubJson(value: unknown): unknown {
    if (typeof value === 'string') return this.scrub(value);
    if (Array.isArray(value)) return value.map((v) => this.scrubJson(v));
    if (typeof value === 'object' && value !== null) {
      const out: Record<string, unknown> = {};
      for (const [k, v] of Object.entries(value)) out[this.scrub(k)] = this.scrubJson(v);
      return out;
    }
    return value;
  }
}

/** A query string with secret-named parameter values replaced; the rest is kept as written. */
export function redactQuery(query: string, redactor: Redactor): string {
  return query
    .split('&')
    .map((segment) => {
      const eq = segment.indexOf('=');
      if (eq < 0) return segment;
      const name = segment.substring(0, eq);
      let decoded = name;
      try {
        decoded = decodeURIComponent(name.replace(/\+/g, ' '));
      } catch {
        // keep the raw name
      }
      if (!isSecretName(decoded, true)) return segment;
      const value = segment.substring(eq + 1);
      try {
        redactor.note(decodeURIComponent(value.replace(/\+/g, ' ')));
      } catch {
        redactor.note(value);
      }
      return `${name}=${REDACTED}`;
    })
    .join('&');
}
