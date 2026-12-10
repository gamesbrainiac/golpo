// URL rules for plugin output, ported from
// packages/golpo_core/lib/src/plugins/contracts/contract_url.dart (REF-114). The app parses with Dart's
// `Uri`, which normalises what it keeps (escapes, dot segments, host case, default port); the parts of
// that which show in a verdict are reproduced here and pinned by the shared vectors.
import type { DomainAllowlist } from '../manifest/allowlist.js';
import { SPECIAL_USE_NAMES } from '../manifest/allowlist.js';
import { normalizeHostName } from '../manifest/host-name.js';
import { getLimits } from '../policy/limits.js';
import type { ContractReason } from './result.js';

export type UrlOutcome = { readonly url: string; readonly reason?: undefined } | { readonly url?: undefined; readonly reason: ContractReason };

const UNSAFE_URL_TEXT = /[\\\s\x00-\x1f\x7f-￿]/;
const AUTHORITY = /^([A-Za-z][A-Za-z0-9+.-]*):\/\/([^/?#]*)/;
const REG_NAME = /^[A-Za-z0-9\-._~!$&'()*+,;=]*$/;

const UNRESERVED = /[A-Za-z0-9\-._~]/;
const SUB_DELIMS = "!$&'()*+,;=";
const hex = (c: number): string => c.toString(16).toUpperCase().padStart(2, '0');

/** Dart's `Uri` component normalisation: unreserved escapes decoded, other escapes upper-cased, the rest escaped. */
function normalizeComponent(text: string, extraAllowed: string): string {
  let out = '';
  for (let i = 0; i < text.length; i++) {
    const ch = text[i] as string;
    if (ch === '%') {
      const digits = text.substring(i + 1, i + 3);
      if (/^[0-9A-Fa-f]{2}$/.test(digits)) {
        const decoded = String.fromCharCode(parseInt(digits, 16));
        out += UNRESERVED.test(decoded) ? decoded : `%${digits.toUpperCase()}`;
        i += 2;
      } else {
        out += '%25';
      }
    } else if (UNRESERVED.test(ch) || SUB_DELIMS.includes(ch) || extraAllowed.includes(ch)) {
      out += ch;
    } else {
      out += `%${hex(ch.charCodeAt(0))}`;
    }
  }
  return out;
}

/** RFC 3986 section 5.2.4, as Dart applies it to the path of a URL with an authority. */
function removeDotSegments(path: string): string {
  let input = path;
  const output: string[] = [];
  while (input !== '') {
    if (input.startsWith('../')) input = input.substring(3);
    else if (input.startsWith('./')) input = input.substring(2);
    else if (input.startsWith('/./')) input = input.substring(2);
    else if (input === '/.') input = '/';
    else if (input.startsWith('/../')) {
      input = input.substring(3);
      output.pop();
    } else if (input === '/..') {
      input = '/';
      output.pop();
    } else if (input === '.' || input === '..') input = '';
    else {
      const next = input.indexOf('/', 1);
      const segment = next < 0 ? input : input.substring(0, next);
      output.push(segment);
      input = input.substring(segment.length);
    }
  }
  return output.join('');
}

function portNumber(text: string): number | undefined {
  if (!/^[0-9]+$/.test(text)) return undefined;
  const n = Number(text);
  return n > 65535 ? undefined : n;
}

interface Parsed {
  readonly scheme: string;
  /** The host as Dart reads it: lower case, brackets removed; an escaped character shows as `%`. */
  readonly host: string;
  /** The port written; undefined when absent or empty. */
  readonly port: number | undefined;
  readonly path: string;
  readonly query: string | undefined;
}

/** Dart's `Uri.tryParse` for a URL whose text passed the unsafe-character check; undefined when Dart throws. */
function parse(text: string): Parsed | undefined {
  const m = AUTHORITY.exec(text);
  if (m === null) return undefined;
  const scheme = (m[1] as string).toLowerCase();
  const authority = m[2] as string;
  const rest = text.substring(m[0].length);
  const hash = rest.indexOf('#');
  const beforeFragment = hash < 0 ? rest : rest.substring(0, hash);
  const question = beforeFragment.indexOf('?');
  const rawPath = question < 0 ? beforeFragment : beforeFragment.substring(0, question);
  const rawQuery = question < 0 ? undefined : beforeFragment.substring(question + 1);

  let host: string;
  let portText: string;
  const bracketed = authority.startsWith('[');
  if (bracketed) {
    const close = authority.indexOf(']');
    if (close < 0) return undefined;
    host = authority.substring(1, close);
    const after = authority.substring(close + 1);
    if (after !== '' && !after.startsWith(':')) return undefined;
    portText = after.substring(1);
  } else {
    const colon = authority.indexOf(':');
    host = colon < 0 ? authority : authority.substring(0, colon);
    portText = colon < 0 ? '' : authority.substring(colon + 1);
  }
  let port: number | undefined;
  if (portText !== '') {
    port = portNumber(portText);
    if (port === undefined) return undefined;
  }
  // Characters a registered name may not hold are escaped by Dart; the caller refuses them like a `%`.
  const lowered = host.toLowerCase();
  return {
    scheme,
    host: bracketed || REG_NAME.test(lowered) ? lowered : `${lowered}%`,
    port,
    path: removeDotSegments(normalizeComponent(rawPath, ':@/')),
    query: rawQuery === undefined ? undefined : normalizeComponent(rawQuery, ':@/?'),
  };
}

/**
 * Checks `text` as a URL the app may fetch or open: at most `urlMaxLength` characters, printable ASCII, no
 * backslash or whitespace, scheme `https`, an authority with no user info, the default port, and a host
 * that `normalizeHostName` accepts. The fragment is dropped. With an `allowlist` the host must also be
 * allowed by it; without one it must look public (not single-label, not under a special-use top level).
 * The returned URL carries the normalised host that was checked.
 */
export function checkContractUrl(text: string, allowlist?: DomainAllowlist): UrlOutcome {
  const fail = (reason: ContractReason): UrlOutcome => ({ reason });
  if (text.length > getLimits().contracts.urlMaxLength) return fail('too-long');
  if (UNSAFE_URL_TEXT.test(text)) return fail('invalid-url');
  const authority = AUTHORITY.exec(text);
  if (authority === null || /[@%]/.test(authority[2] as string)) return fail('invalid-url');
  const parsed = parse(text);
  if (
    parsed === undefined ||
    parsed.scheme !== 'https' ||
    parsed.host === '' ||
    parsed.host.includes('%') ||
    (parsed.port !== undefined && parsed.port !== 443)
  ) {
    return fail('invalid-url');
  }
  const normalized = normalizeHostName(parsed.host);
  const finish = (host: string): UrlOutcome => ({
    url: `https://${host}${parsed.path}${parsed.query === undefined ? '' : `?${parsed.query}`}`,
  });
  if (allowlist !== undefined) {
    return normalized !== undefined && allowlist.allowsHost(normalized) ? finish(normalized) : fail('url-not-allowed');
  }
  if (normalized === undefined) return fail('invalid-url');
  const labels = normalized.split('.');
  if (labels.length < 2 || SPECIAL_USE_NAMES.has(labels[labels.length - 1] as string)) return fail('url-not-allowed');
  return finish(normalized);
}
