// URL rules of the mock host's `fetch` (task REF-112): the checks the app makes
// on the first URL and on every redirect target (secure_http_client.dart
// `_checkFirstUrl` / `_checkRedirectTarget`), on top of the SDK's port of the
// allowlist (manifest/allowlist.ts: `checkedUrlHost`, `DomainAllowlist`), which
// this file reuses and does not duplicate. It also derives the forms the mock
// needs: the URL text the plugin sees as `response.url` and the key fixtures
// are matched by.
import { checkedUrlHost, type DomainAllowlist } from '../manifest/allowlist.js';
import { normalizeHostName } from '../manifest/host-name.js';

/** URL text that parsers disagree about (the app's `_ambiguousUrlText`). */
const AMBIGUOUS = /[\\\s\x00-\x1F\x7F]/;

/** A request URL that passed the app's rules. */
export interface RequestUrl {
  /** The normalised host that was checked against the allowlist. */
  readonly host: string;
  /** The path as written (may be empty), without query and fragment. */
  readonly path: string;
  /** The query as written (without `?`), or undefined. */
  readonly query: string | undefined;
  /**
   * The URL as the app reports it in `response.url`: normalised host, an
   * explicit port kept as `:443`, path and query as written, no fragment.
   */
  readonly display: string;
}

/** Why a URL is refused, with the app's reason token. */
export type UrlRefusal = 'insecure-scheme' | 'domain-not-allowed';

function split(url: string, host: string): RequestUrl {
  const afterScheme = url.substring(url.indexOf(':') + 1);
  const rest = afterScheme.substring(2);
  const authorityEnd = rest.search(/[/?#]/);
  const authority = authorityEnd < 0 ? rest : rest.substring(0, authorityEnd);
  let tail = authorityEnd < 0 ? '' : rest.substring(authorityEnd);
  const hash = tail.indexOf('#');
  if (hash >= 0) tail = tail.substring(0, hash);
  const question = tail.indexOf('?');
  const path = question < 0 ? tail : tail.substring(0, question);
  const query = question < 0 ? undefined : tail.substring(question + 1);
  const port = authority.lastIndexOf(':') >= 0 && authority.substring(authority.lastIndexOf(':') + 1) !== '' ? ':443' : '';
  return { host, path, query, display: `https://${host}${port}${path}${query === undefined ? '' : `?${query}`}` };
}

/**
 * The app's first-URL rules, before any allowlist question: length, ambiguous
 * text, scheme. Returns the refusal or undefined when the URL may be looked at.
 * (`secure_http_client.dart` `_checkFirstUrl`, then `DomainAllowlist.checkedUri`.)
 */
export function checkFirstUrl(
  url: string,
  allowlist: DomainAllowlist,
  maxLength: number,
): RequestUrl | UrlRefusal {
  if (url.length > maxLength || AMBIGUOUS.test(url)) return 'domain-not-allowed';
  const scheme = /^([A-Za-z][A-Za-z0-9+.-]*):/.exec(url);
  if (scheme === null || (scheme[1] as string).toLowerCase() !== 'https') return 'insecure-scheme';
  return checkAllowed(url, allowlist);
}

/** A redirect `Location` resolved against the current URL and checked as the app does (any refusal is `domain-not-allowed`). */
export function checkRedirectTarget(
  current: RequestUrl,
  location: string,
  allowlist: DomainAllowlist,
  maxLength: number,
): RequestUrl | UrlRefusal {
  if (location.length > maxLength || AMBIGUOUS.test(location)) return 'domain-not-allowed';
  // A reference with a scheme is absolute (Dart's `resolveUri` does not resolve `https:host` against the
  // base, the WHATWG parser does); only a scheme-less one is resolved against the current URL.
  let target = location;
  if (!/^[A-Za-z][A-Za-z0-9+.-]*:/.test(location)) {
    try {
      target = new URL(location, current.display).href;
    } catch {
      return 'domain-not-allowed';
    }
  }
  if (target.length > maxLength) return 'domain-not-allowed';
  const result = checkAllowed(target, allowlist);
  return result === 'insecure-scheme' ? 'domain-not-allowed' : result;
}

/** An https URL with a valid host name, whatever the allowlist says (the shape of a fixture's URL); undefined when refused. */
export function parseUrlShape(url: string): RequestUrl | undefined {
  if (AMBIGUOUS.test(url)) return undefined;
  const decoded = checkedUrlHost(url);
  const host = decoded === undefined ? undefined : normalizeHostName(decoded);
  return host === undefined ? undefined : split(url, host);
}

function checkAllowed(url: string, allowlist: DomainAllowlist): RequestUrl | UrlRefusal {
  const shape = parseUrlShape(url);
  return shape === undefined || !allowlist.allowsHost(shape.host) ? 'domain-not-allowed' : shape;
}

/** Percent-escape hex digits in upper case, so two spellings of one path compare equal. */
function upperEscapes(text: string): string {
  return text.replace(/%[0-9a-fA-F]{2}/g, (m) => m.toUpperCase());
}

function decodeLoose(text: string): string {
  try {
    return decodeURIComponent(text);
  } catch {
    return text;
  }
}

/** The path of a URL as used for matching: empty is `/`, escape hex digits in upper case. */
export function matchPath(url: RequestUrl): string {
  return upperEscapes(url.path === '' ? '/' : url.path);
}

/** Splits a query (or a form body) into decoded name/value pairs, in source order; empty segments are dropped. */
export function parsePairs(text: string | undefined): [string, string][] {
  if (text === undefined || text === '') return [];
  const pairs: [string, string][] = [];
  for (const segment of text.split('&')) {
    if (segment === '') continue;
    const eq = segment.indexOf('=');
    const name = eq < 0 ? segment : segment.substring(0, eq);
    const value = eq < 0 ? '' : segment.substring(eq + 1);
    pairs.push([decodeLoose(name.replace(/\+/g, ' ')), decodeLoose(value.replace(/\+/g, ' '))]);
  }
  return pairs;
}
