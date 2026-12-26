/// `host.crypto` (board task PLG-314 of add-plugin-runtime; plugin-host-api
/// spec, "Cryptographic helpers"; owner decision of 2026-12-15 in
/// `openspec/config.yaml`): secure random bytes and SHA-256 for every
/// plugin, with no permission, so that account plugins can make an OAuth
/// `state` and a PKCE verifier and challenge without `Math.random`.
///
/// **Bytes cross the bridge as standard base64 text** with padding (RFC 4648
/// section 4), the convention `host.fetch` already uses for binary data
/// (`{ "base64": "..." }` request bodies, `responseType: 'bytes'`).
///
/// - `crypto.randomBytes(length)` resolves to the base64 text of `length`
///   bytes from the platform's secure generator ([Random.secure], which
///   reads the operating system's CSPRNG). `length` is an integer from 1 to
///   [maxCryptoRandomBytes]. Nothing of the JavaScript engine is used: the
///   bytes are made here, on the host side of the bridge, so the plugin can
///   neither seed nor observe the generator, and `Math.random` is untouched.
/// - `crypto.sha256(data)` resolves to the base64 text of the 32-byte
///   SHA-256 digest of `data`: a string, hashed as its UTF-8 bytes, or the
///   object `{ "base64": "..." }` holding canonical standard base64 text
///   (padding required, no URL-safe alphabet, no stray bits: the text must
///   be exactly what encoding its bytes gives). The input may be at most
///   [maxCryptoHashInputBytes] bytes; a larger input is refused from its
///   length before any byte is hashed. A string with a lone surrogate has
///   no UTF-8 form and is refused (as in `host.storage`).
///
/// **Errors** are [HostCallError]s with code `plugin-fault` and reason
/// `invalid-argument`: a wrong argument count or type, a length out of
/// range, malformed base64 or an oversize input. Messages never contain the
/// input or the output.
///
/// **Nothing is logged.** The service has no log sink and writes nothing
/// anywhere; inputs and outputs exist only in the call and its answer.
///
/// The calls are ordinary async host calls: each counts against the
/// plugin's `maxHostCallsInFlight`, its CPU budget while its code runs and
/// its call's wall-clock deadline, like any other host call.
///
/// **Where they run** (task 2.20). `sha256` is computed in the plugin's own
/// worker isolate ([sha256Call]), one hash per event, so hashing without
/// pause delays neither the picture nor another plugin, and a cancel or a
/// kill ends it between two hashes. It has no handler on the UI isolate.
/// `randomBytes` is made on the UI isolate: the generator is the host's.
library;

import 'dart:convert';
import 'dart:math';

import 'package:cryptography/dart.dart';

import '../policy.dart';
import '../runtime/host_bridge.dart';
import 'host_service_router.dart';

/// The `crypto.randomBytes` handler and the `crypto.sha256` computation.
/// Stateless apart from its generator: one instance serves every plugin.
final class PluginCryptoService {
  /// A service drawing random bytes from the platform's secure generator.
  /// There is deliberately no way to pass another generator: no test seam
  /// may weaken the bytes a plugin receives.
  PluginCryptoService();

  final Random _random = Random.secure();

  /// The handler of `crypto.randomBytes`, for a [HostServiceRouter]. It
  /// validates the call's arguments strictly. `crypto.sha256` has none: the
  /// plugin's worker answers it.
  Map<String, HostMemberHandler> get hostMembers => {
    'crypto.randomBytes': (r) async => randomBytes(_only(r.member, r.args)),
  };

  /// The standard base64 text of [length] secure random bytes.
  String randomBytes(Object? length) {
    if (length is! int || length < 1 || length > maxCryptoRandomBytes) {
      throw _invalid(
        'the length must be an integer from 1 to $maxCryptoRandomBytes',
      );
    }
    final bytes = List<int>.generate(
      length,
      (_) => _random.nextInt(_byteValues),
      growable: false,
    );
    return base64.encode(bytes);
  }

  /// `crypto.sha256` with the call's [args], for the worker isolate.
  static String sha256Call(List<Object?> args) =>
      sha256(_only('crypto.sha256', args));

  /// The standard base64 text of the SHA-256 digest of [data] (a string,
  /// hashed as UTF-8, or `{"base64": "..."}`).
  static String sha256(Object? data) {
    final bytes = _hashInput(data);
    return base64.encode(const DartSha256().hashSync(bytes).bytes);
  }
}

/// How many values one byte has (`Random.nextInt` takes the exclusive
/// bound).
const int _byteValues = 256; // not-a-limit: the size of a byte's range

/// The bytes [data] stands for, refused when malformed or larger than
/// [maxCryptoHashInputBytes]. Every size check runs before any byte is
/// encoded, decoded or hashed past the cap.
List<int> _hashInput(Object? data) {
  if (data is String) {
    // A UTF-16 code unit is at least one UTF-8 byte, so a longer string is
    // over the cap without encoding it.
    if (data.length > maxCryptoHashInputBytes) throw _tooLarge();
    if (_hasLoneSurrogate(data)) {
      throw _invalid('the text has a lone surrogate and no UTF-8 form');
    }
    final bytes = utf8.encode(data);
    if (bytes.length > maxCryptoHashInputBytes) throw _tooLarge();
    return bytes;
  }
  if (data is Map) {
    final b64 = data['base64'];
    if (data.length != 1 || b64 is! String) {
      throw _invalid('a bytes argument must be exactly {"base64": "..."}');
    }
    // Four characters of base64 carry at most three bytes.
    if (b64.length > _maxBase64Chars) throw _tooLarge();
    final bytes = _canonicalBase64(b64);
    if (bytes == null) {
      throw _invalid('the bytes are not canonical standard base64');
    }
    if (bytes.length > maxCryptoHashInputBytes) throw _tooLarge();
    return bytes;
  }
  throw _invalid('the data must be a string or {"base64": "..."}');
}

/// The longest base64 text that can decode to [maxCryptoHashInputBytes]
/// bytes.
const int _maxBase64Chars = (maxCryptoHashInputBytes + 2) ~/ 3 * 4;

/// The bytes of [text] when it is canonical standard base64 with padding,
/// else null. Canonical means re-encoding gives [text] back, which refuses
/// the URL-safe alphabet, missing padding, whitespace and non-zero unused
/// bits, so the app and the SDK's mock host accept exactly the same texts.
List<int>? _canonicalBase64(String text) {
  try {
    final bytes = base64.decode(text);
    return base64.encode(bytes) == text ? bytes : null;
  } on FormatException {
    return null;
  }
}

bool _hasLoneSurrogate(String s) {
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    if (c >= 0xD800 && c <= 0xDBFF) {
      if (i + 1 < s.length) {
        final d = s.codeUnitAt(i + 1);
        if (d >= 0xDC00 && d <= 0xDFFF) {
          i++;
          continue;
        }
      }
      return true;
    }
    if (c >= 0xDC00 && c <= 0xDFFF) return true;
  }
  return false;
}

HostCallError _tooLarge() =>
    _invalid('the data is over $maxCryptoHashInputBytes bytes');

HostCallError _invalid(String message) =>
    HostCallError('plugin-fault', message, reason: 'invalid-argument');

/// The one argument of [member].
Object? _only(String member, List<Object?> args) {
  if (args.length != 1) throw _invalid('$member takes 1 argument');
  return args.single;
}
