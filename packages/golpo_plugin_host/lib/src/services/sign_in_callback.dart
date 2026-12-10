/// The sign-in callback address (task 4.8 of add-plugin-runtime;
/// plugin-host-api spec, "Sign-in callback address per flavour"; design D7
/// "Callback address").
///
/// `host.auth.callbackUrl` is `<scheme>://callback/<plugin id>`, where the
/// scheme is `golpo-plugin` in the store flavour and `golpo-open-plugin` in
/// the open flavour. Plugin ids are lower-case ASCII letters, digits, dots
/// and hyphens (the manifest grammar), so the id needs no encoding and the
/// address is a valid URL for every legal id; ids are unique, so two
/// plugins never share an address.
///
/// A navigation completes a sheet only when it is exactly the address of
/// the plugin that opened the sheet, optionally followed by a query and a
/// fragment ([SignInCallbackAddress.accepts]):
///
/// - the scheme and the `callback` authority compare case-insensitively
///   (platforms may report either case), everything else exactly;
/// - no userinfo, no port, no other host, no extra path (`/<id>/x`, a
///   trailing slash), no percent-encoded spelling of the id;
/// - no whitespace, control character or backslash anywhere, and at most
///   [signInMaxCallbackUrlChars] characters.
///
/// The query and the fragment are returned to the plugin as they came
/// (they carry the store's `code` and `state`); the sign-in service
/// registers their parameter values as secrets so logs hide them.
library;

import '../policy.dart';

/// The app flavours (add-open-distribution design D1), as far as sign-in is
/// concerned: each registers only its own callback scheme.
enum SignInFlavour {
  /// The App Store / Play flavour (`GOLPO_STORE_SAFE=true`).
  store('golpo-plugin'),

  /// The open flavour (the default of a build without the define).
  open('golpo-open-plugin');

  const SignInFlavour(this.scheme);

  /// The callback URL scheme of this flavour.
  final String scheme;

  /// This build's flavour. Store-safe mode is on exactly in the store
  /// flavour (docs/store-safe-mode.md: the flavour constants assert that
  /// `GOLPO_FLAVOUR` and `GOLPO_STORE_SAFE` agree), so the scheme follows
  /// [golpoStoreSafe] and no other place reads the environment.
  static const SignInFlavour current = golpoStoreSafe ? store : open;
}

/// The authority of every callback address.
const String signInCallbackAuthority = 'callback';

/// The callback address of one plugin in one flavour.
final class SignInCallbackAddress {
  /// The address of [pluginId] (a verified manifest id) in [flavour].
  const SignInCallbackAddress(this.pluginId, {required this.flavour});

  final String pluginId;
  final SignInFlavour flavour;

  /// `<scheme>://callback/<plugin id>`: the value of `host.auth.callbackUrl`.
  String get url => '$_head/$pluginId';

  String get _head => '${flavour.scheme}://$signInCallbackAuthority';

  /// Whether a navigation to [candidate] completes this plugin's sheet: see
  /// the library comment. Another plugin's address, another flavour's
  /// scheme, a longer path or a look-alike is refused.
  bool accepts(String candidate) {
    if (candidate.length > signInMaxCallbackUrlChars) return false;
    for (final c in candidate.codeUnits) {
      // Controls, space, DEL and anything outside ASCII: a real callback is
      // percent-encoded ASCII.
      if (c <= 0x20 || c >= 0x7F || c == 0x5C) return false;
    }
    final head = _head;
    final full = url;
    if (candidate.length < full.length) return false;
    if (candidate.substring(0, head.length).toLowerCase() != head) {
      return false;
    }
    if (candidate.substring(head.length, full.length) != '/$pluginId') {
      return false;
    }
    if (candidate.length > full.length) {
      final next = candidate[full.length];
      if (next != '?' && next != '#') return false;
    }
    final parsed = Uri.tryParse(candidate);
    if (parsed == null) return false;
    return parsed.scheme == flavour.scheme &&
        parsed.host == signInCallbackAuthority &&
        parsed.userInfo.isEmpty &&
        !parsed.hasPort &&
        parsed.path == '/$pluginId';
  }

  /// The parameter values of an accepted [callback]'s query and fragment
  /// (fragment read as a query, the OAuth implicit form), for secret
  /// registration. Malformed escapes are kept raw.
  static List<String> parameterValues(String callback) {
    final out = <String>[];
    final hash = callback.indexOf('#');
    final query = callback.indexOf('?');
    final parts = <String>[
      if (query >= 0)
        callback.substring(query + 1, hash > query ? hash : callback.length),
      if (hash >= 0) callback.substring(hash + 1),
    ];
    for (final part in parts) {
      for (final pair in part.split('&')) {
        final eq = pair.indexOf('=');
        final raw = eq < 0 ? pair : pair.substring(eq + 1);
        if (raw.isEmpty) continue;
        out.add(raw);
        final decoded = _decode(raw);
        if (decoded != raw) out.add(decoded);
      }
    }
    return out;
  }

  static String _decode(String raw) {
    try {
      return Uri.decodeQueryComponent(raw);
    } on FormatException {
      return raw;
    } on ArgumentError {
      return raw;
    }
  }

  @override
  String toString() => 'SignInCallbackAddress($url)';
}
