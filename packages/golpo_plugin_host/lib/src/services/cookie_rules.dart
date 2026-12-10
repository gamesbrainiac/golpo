/// The cookie rules of the per-plugin jar (task 3.5 of add-plugin-runtime):
/// strict `Set-Cookie` parsing, acceptance (host-only versus `Domain`
/// cookies, public suffixes, prefixes), the cookie-date format, domain and
/// path matching and the order cookies are sent in. Pure functions: no
/// database, no clock of their own.
///
/// **Why a parser of our own and not `dart:io`'s `Cookie.fromSetCookieValue`.**
/// That parser is lenient where a credential store must not be (it accepts
/// control characters, any size, any `Domain`, and keeps the first of
/// duplicate attributes), cannot tell a host-only cookie from a `Domain`
/// one, throws on input it dislikes (a hostile server must not be able to
/// fail a response by sending one bad cookie), reads only two date formats
/// and its `Max-Age` handling differs from RFC 6265. This follows RFC 6265
/// section 5 and the hardening of RFC 6265bis, with the departures listed
/// below.
///
/// **Departures from RFC 6265.**
///
/// * A `Set-Cookie` with a control character (anything below space except
///   tab, or DEL), a name or value outside printable ASCII, a name that is
///   empty or has a space, `"`, `,`, `;`, `=` or `\`, or a name+value over
///   [cookieMaxNameValueBytes] is ignored whole (RFC 6265bis allows more
///   octets; the jar sends values back in a header that the HTTP client only
///   accepts as printable ASCII, and a cookie that could not be sent is
///   better not stored).
/// * An attribute value over [cookieMaxAttributeValueBytes], more than
///   [cookieMaxAttributes] attributes, and unknown attributes are ignored
///   (the cookie stays).
/// * `Max-Age` and `Expires` are cut to [cookieMaxLifetime] (400 days).
///   Session cookies are given [cookieSessionLifetime] and persist.
/// * `__Secure-` and `__Host-` prefixes (checked case-insensitively, as
///   RFC 6265bis now does) are enforced: `__Secure-` needs `Secure`;
///   `__Host-` needs `Secure`, no `Domain` and `Path=/`.
/// * A `Domain` that is a public suffix (Public Suffix List of
///   `golpo_core`, private section included) is refused unless it equals
///   the response host, which makes the cookie host-only. A `Domain` that
///   does not domain-match the response host is refused (so a sibling
///   domain is never reachable), and an invalid or empty one is refused or
///   ignored as RFC 6265 says. Response hosts that are IP addresses get no
///   cookies (never happens: the allowlist has no IPs).
/// * `Secure` is stored but every request is HTTPS, so every cookie is sent
///   whatever its flag; `HttpOnly` and `SameSite` are stored and not
///   enforced (plugins never read the jar, and a request made by the host
///   for a plugin has no browsing context to be same-site with).
library;

import 'dart:convert';

import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';

/// A parsed `Set-Cookie`, not yet checked against the response it came with.
final class RawCookie {
  const RawCookie({
    required this.name,
    required this.value,
    this.domainAttribute,
    this.pathAttribute,
    this.expires,
    this.maxAgeSeconds,
    this.secure = false,
    this.httpOnly = false,
    this.sameSite,
  });

  final String name;
  final String value;

  /// The `Domain` attribute value as sent (null when absent or ignored).
  final String? domainAttribute;

  /// The `Path` attribute value as sent (null when absent or ignored).
  final String? pathAttribute;

  /// The parsed `Expires`, or null when absent or unparsable.
  final DateTime? expires;

  /// The `Max-Age` in seconds, clamped to a safe integer range.
  final int? maxAgeSeconds;
  final bool secure;
  final bool httpOnly;

  /// `strict`, `lax` or `none`, or null.
  final String? sameSite;

  /// Never shows the value.
  @override
  String toString() => 'RawCookie($name)';
}

/// A cookie as the jar keeps it.
final class StoredCookie {
  StoredCookie({
    required this.name,
    required this.value,
    required this.domain,
    required this.hostOnly,
    required this.path,
    required this.expires,
    required this.session,
    required this.secure,
    required this.httpOnly,
    required this.sameSite,
    required this.created,
    required this.lastAccess,
  });

  final String name;
  final String value;

  /// The host for a host-only cookie, the `Domain` otherwise; normalised.
  final String domain;
  final bool hostOnly;
  final String path;
  final DateTime expires;

  /// Had neither `Expires` nor `Max-Age`.
  final bool session;
  final bool secure;
  final bool httpOnly;
  final String? sameSite;

  /// When the cookie (this name, domain and path) was first stored.
  DateTime created;
  DateTime lastAccess;

  /// The identity of the cookie: replacing a cookie means the same key.
  String get key => cookieKey(domain, path, name);

  /// What the cookie counts toward the jar's byte limit.
  int get sizeBytes =>
      utf8.encode(name).length +
      utf8.encode(value).length +
      domain.length +
      path.length +
      cookieEntryOverheadBytes;

  bool isExpired(DateTime now) => !expires.isAfter(now);

  /// A copy with other timestamps.
  StoredCookie copy() => StoredCookie(
    name: name,
    value: value,
    domain: domain,
    hostOnly: hostOnly,
    path: path,
    expires: expires,
    session: session,
    secure: secure,
    httpOnly: httpOnly,
    sameSite: sameSite,
    created: created,
    lastAccess: lastAccess,
  );

  /// Names and hosts only, never the value.
  @override
  String toString() => 'Cookie($name; ${hostOnly ? '' : '.'}$domain$path)';
}

/// The key of a cookie: domain, path and name (RFC 6265 section 5.3).
String cookieKey(String domain, String path, String name) =>
    '$domain\u0000$path\u0000$name';

final _ctl = RegExp(r'[\x00-\x08\x0A-\x1F\x7F]');
final _printable = RegExp(r'^[\x20-\x7E]*$');
final _badName = RegExp(r'[\x00-\x20"\x2C;=\\\x7F-￿]');
final _maxAge = RegExp(r'^-?[0-9]+$');

/// Parses one `Set-Cookie` header value; null when it must be ignored
/// (malformed, oversized). Never throws.
RawCookie? parseSetCookie(String header) {
  if (header.length > cookieMaxNameValueBytes + cookieSetCookieSlackBytes) {
    return null;
  }
  if (_ctl.hasMatch(header)) return null;
  final parts = header.split(';');
  final pair = parts.first;
  final eq = pair.indexOf('=');
  if (eq < 0) return null;
  final name = pair.substring(0, eq).trim();
  final value = pair.substring(eq + 1).trim();
  if (name.isEmpty || _badName.hasMatch(name)) return null;
  if (!_printable.hasMatch(value)) return null;
  // Printable ASCII: characters are bytes.
  if (name.length + value.length > cookieMaxNameValueBytes) return null;

  String? domain;
  String? path;
  DateTime? expires;
  int? maxAge;
  var secure = false;
  var httpOnly = false;
  String? sameSite;
  final attributes = parts.skip(1).take(cookieMaxAttributes);
  for (final raw in attributes) {
    final i = raw.indexOf('=');
    final attrName = (i < 0 ? raw : raw.substring(0, i)).trim().toLowerCase();
    final attrValue = i < 0 ? '' : raw.substring(i + 1).trim();
    if (utf8.encode(attrValue).length > cookieMaxAttributeValueBytes) continue;
    switch (attrName) {
      case 'domain':
        // The last one wins (RFC 6265 5.3 step 2 and 5.2).
        domain = attrValue.isEmpty ? null : attrValue;
      case 'path':
        path = attrValue.isEmpty || !attrValue.startsWith('/')
            ? null
            : attrValue;
      case 'expires':
        expires = parseCookieDate(attrValue);
      case 'max-age':
        if (_maxAge.hasMatch(attrValue)) maxAge = _clampSeconds(attrValue);
      case 'secure':
        secure = true;
      case 'httponly':
        httpOnly = true;
      case 'samesite':
        final v = attrValue.toLowerCase();
        sameSite = const {'strict', 'lax', 'none'}.contains(v) ? v : null;
    }
  }
  return RawCookie(
    name: name,
    value: value,
    domainAttribute: domain,
    pathAttribute: path,
    expires: expires,
    maxAgeSeconds: maxAge,
    secure: secure,
    httpOnly: httpOnly,
    sameSite: sameSite,
  );
}

int _clampSeconds(String digits) {
  const limit = cookieMaxAgeClampSeconds;
  final n = int.tryParse(digits);
  if (n == null) return digits.startsWith('-') ? -limit : limit;
  return n.clamp(-limit, limit);
}

/// Checks [raw], received with the response to [url], and makes the cookie
/// to store. Null means the cookie is refused (not a failure: the response
/// is unaffected). An already expired result (see [StoredCookie.isExpired])
/// is a deletion of the cookie of the same key.
StoredCookie? acceptCookie(RawCookie raw, Uri url, DateTime now) {
  if (url.scheme != 'https') return null;
  final host = normalizeHostName(url.host);
  if (host == null) return null;
  if (raw.name.isEmpty || _badName.hasMatch(raw.name)) return null;
  if (!_printable.hasMatch(raw.value) || _ctl.hasMatch(raw.value)) return null;
  if (raw.name.length + raw.value.length > cookieMaxNameValueBytes) return null;

  var domain = host;
  var hostOnly = true;
  final attribute = raw.domainAttribute;
  if (attribute != null) {
    var d = attribute.startsWith('.') ? attribute.substring(1) : attribute;
    if (d.isEmpty) return null;
    d = normalizeHostName(d) ?? '';
    if (d.isEmpty) return null;
    if (isPublicSuffix(d)) {
      // Only a response from the suffix host itself may set it, host-only.
      if (d != host) return null;
    } else {
      if (!domainMatches(host, d)) return null;
      domain = d;
      hostOnly = false;
    }
  }

  final path = raw.pathAttribute ?? defaultCookiePath(url.path);

  final lower = raw.name.toLowerCase();
  if (lower.startsWith('__secure-') && !raw.secure) return null;
  if (lower.startsWith('__host-')) {
    if (!raw.secure ||
        raw.domainAttribute != null ||
        raw.pathAttribute != '/') {
      return null;
    }
  }

  DateTime expires;
  var session = false;
  final maxAge = raw.maxAgeSeconds;
  if (maxAge != null) {
    expires = maxAge <= 0
        ? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true)
        : now.add(Duration(seconds: maxAge));
  } else if (raw.expires != null) {
    expires = raw.expires!;
  } else {
    session = true;
    expires = now.add(cookieSessionLifetime);
  }
  final latest = now.add(cookieMaxLifetime);
  if (expires.isAfter(latest)) expires = latest;

  return StoredCookie(
    name: raw.name,
    value: raw.value,
    domain: domain,
    hostOnly: hostOnly,
    path: path,
    expires: expires.toUtc(),
    session: session,
    secure: raw.secure,
    httpOnly: raw.httpOnly,
    sameSite: raw.sameSite,
    created: now,
    lastAccess: now,
  );
}

/// RFC 6265 section 5.1.3: [host] equals [domain] or ends with `.domain`
/// (both normalised, neither an IP address).
bool domainMatches(String host, String domain) =>
    host == domain || host.endsWith('.$domain');

/// RFC 6265 section 5.1.4: the directory of [uriPath] (`/` when there is
/// none or it has only one `/`).
String defaultCookiePath(String uriPath) {
  if (uriPath.isEmpty || !uriPath.startsWith('/')) return '/';
  final last = uriPath.lastIndexOf('/');
  return last == 0 ? '/' : uriPath.substring(0, last);
}

/// RFC 6265 section 5.1.4: whether a cookie of [cookiePath] is sent for a
/// request to [requestPath].
bool pathMatches(String requestPath, String cookiePath) {
  final path = requestPath.isEmpty ? '/' : requestPath;
  if (path == cookiePath) return true;
  if (!path.startsWith(cookiePath)) return false;
  return cookiePath.endsWith('/') || path[cookiePath.length] == '/';
}

/// Whether [cookie] is sent to [host] (normalised) at [requestPath].
bool cookieMatches(StoredCookie cookie, String host, String requestPath) =>
    (cookie.hostOnly
        ? cookie.domain == host
        : domainMatches(host, cookie.domain)) &&
    pathMatches(requestPath, cookie.path);

/// RFC 6265 section 5.4 step 2: longer paths first, then earlier creation
/// (then the key, so the order is stable).
int compareForSending(StoredCookie a, StoredCookie b) {
  final byPath = b.path.length.compareTo(a.path.length);
  if (byPath != 0) return byPath;
  final byCreation = a.created.compareTo(b.created);
  if (byCreation != 0) return byCreation;
  return a.key.compareTo(b.key);
}

const _months = [
  'jan',
  'feb',
  'mar',
  'apr',
  'may',
  'jun',
  'jul',
  'aug',
  'sep',
  'oct',
  'nov',
  'dec',
];

final _delimiters = RegExp(r'[\x09\x20-\x2F\x3B-\x40\x5B-\x60\x7B-\x7E]+');
final _timeToken = RegExp(
  r'^([0-9]{1,2}):([0-9]{1,2}):([0-9]{1,2})(?:[^0-9]|$)',
);
final _dayToken = RegExp(r'^([0-9]{1,2})(?:[^0-9]|$)');
final _yearToken = RegExp(r'^([0-9]{2,4})(?:[^0-9]|$)');

/// RFC 6265 section 5.1.1, the cookie-date algorithm: tolerant of the many
/// formats sites send. Null when [text] has no valid date.
DateTime? parseCookieDate(String text) {
  int? hour;
  int? minute;
  int? second;
  int? day;
  int? month;
  int? year;
  for (final token in text.split(_delimiters)) {
    if (token.isEmpty) continue;
    final time = _timeToken.firstMatch(token);
    if (hour == null && time != null) {
      hour = int.parse(time.group(1)!);
      minute = int.parse(time.group(2)!);
      second = int.parse(time.group(3)!);
      continue;
    }
    final d = _dayToken.firstMatch(token);
    if (day == null && d != null) {
      day = int.parse(d.group(1)!);
      continue;
    }
    if (month == null && token.length >= 3) {
      final m = _months.indexOf(token.substring(0, 3).toLowerCase());
      if (m >= 0) {
        month = m + 1;
        continue;
      }
    }
    final y = _yearToken.firstMatch(token);
    if (year == null && y != null) {
      year = int.parse(y.group(1)!);
    }
  }
  if (hour == null ||
      minute == null ||
      second == null ||
      day == null ||
      month == null ||
      year == null) {
    return null;
  }
  // not-a-limit: RFC 6265 section 5.1.1 date algorithm (two-digit year pivot)
  if (year >= 70 && year <= 99) year += 1900;
  // not-a-limit: RFC 6265 section 5.1.1 date algorithm (two-digit year pivot)
  if (year >= 0 && year <= 69) year += 2000;
  // not-a-limit: RFC 6265 section 5.1.1 (day of month, earliest year)
  if (day < 1 || day > 31 || year < 1601) return null;
  if (hour > 23 || minute > 59 || second > 59) return null;
  final date = DateTime.utc(year, month, day, hour, minute, second);
  return date.day == day ? date : null;
}
