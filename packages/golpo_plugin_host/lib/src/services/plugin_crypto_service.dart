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
/// All isolates share one heap and stop together when it is collected, so
/// the worker does not copy the input there either: [CryptoHasher] reads the
/// arguments where the engine's shim wrote them (task 2.22).
/// `randomBytes` is made on the UI isolate: the generator is the host's.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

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

/// `crypto.sha256` for a worker isolate, from the call's arguments as the
/// JSON bytes the shim wrote. One buffer, reused for every call, holds the
/// input, so a plugin that hashes without pause makes next to no garbage.
/// The answers and refusals are those of [PluginCryptoService.sha256Call].
final class CryptoHasher {
  /// Room for the largest input, and for the up to two bytes more that the
  /// longest accepted base64 text can hold.
  late final Uint8List _input = Uint8List(maxCryptoHashInputBytes + 2);

  /// The answer to a call with the arguments [argsJson], a JSON array.
  String sha256(Uint8List argsJson) {
    final length = _text(argsJson) ?? _bytes(argsJson);
    if (length == null) {
      // A wrong shape: decoded as a whole, to say what is wrong with it.
      return PluginCryptoService.sha256Call(
        jsonDecode(utf8.decode(argsJson)) as List<Object?>,
      );
    }
    if (length > maxCryptoHashInputBytes) throw _tooLarge();
    final sink = const DartSha256().newHashSink()
      ..addSlice(_input, 0, length, false)
      ..close();
    return base64.encode(sink.hashBytes);
  }

  /// Unescapes `["..."]` into [_input] and returns its length in bytes,
  /// which may be over the cap (the rest is not kept). Null for any other
  /// shape.
  int? _text(Uint8List json) {
    final end = json.length - 2; // the closing quote
    if (end < 2 ||
        json[0] != _openArray ||
        json[1] != _quote ||
        json[end + 1] != _closeArray) {
      return null;
    }
    final out = _input;
    var n = 0;
    var i = 2;
    while (true) {
      if (i > end) return null;
      var byte = json[i++];
      if (byte == _quote) return i == end + 1 ? n : null;
      if (byte == _backslash) {
        if (i >= end) return null;
        final escape = json[i++];
        if (escape == _unicodeEscape) {
          if (i + 4 > end) return null;
          byte = 0;
          for (final stop = i + 4; i < stop; i++) {
            final digit = _hexDigit(json[i]);
            if (digit < 0) return null;
            byte = byte << 4 | digit;
          }
          // The shim escapes only control characters this way.
          if (byte >= 0x80) return null;
        } else {
          byte = _escaped(escape);
          if (byte < 0) return null;
        }
      }
      if (n < out.length) out[n] = byte;
      n++;
    }
  }

  /// Decodes `[{"base64":"..."}]` into [_input] and returns its length in
  /// bytes. Null for any other shape.
  int? _bytes(Uint8List json) {
    const from = _bytesPrefix.length;
    final to = json.length - _bytesSuffix.length;
    if (to < from) return null;
    for (var i = 0; i < from; i++) {
      if (json[i] != _bytesPrefix.codeUnitAt(i)) return null;
    }
    for (var i = 0; i < _bytesSuffix.length; i++) {
      if (json[to + i] != _bytesSuffix.codeUnitAt(i)) return null;
    }
    for (var i = from; i < to; i++) {
      // More than one key, or an escape.
      if (json[i] == _quote || json[i] == _backslash) return null;
    }
    if (to - from > _maxBase64Chars) throw _tooLarge();
    if ((to - from) % 4 != 0) throw _notCanonical();
    final out = _input;
    var n = 0;
    for (var i = from; i < to; i += 4) {
      final a = _base64Value(json[i]);
      final b = _base64Value(json[i + 1]);
      final last = i + 4 == to;
      if (last && json[i + 3] == _pad) {
        final two = json[i + 2] == _pad;
        final c = two ? 0 : _base64Value(json[i + 2]);
        final bits = a << 18 | b << 12 | c << 6;
        // The bits after the last byte must be zero.
        if (a | b | c < 0 || bits & (two ? 0xFFFF : 0xFF) != 0) {
          throw _notCanonical();
        }
        out[n++] = bits >> 16;
        if (!two) out[n++] = bits >> 8;
        break;
      }
      final c = _base64Value(json[i + 2]);
      final d = _base64Value(json[i + 3]);
      if (a | b | c | d < 0) throw _notCanonical();
      final bits = a << 18 | b << 12 | c << 6 | d;
      out[n++] = bits >> 16;
      out[n++] = bits >> 8;
      out[n++] = bits;
    }
    return n;
  }
}

const _bytesPrefix = '[{"base64":"';
const _bytesSuffix = '"}]';

const _openArray = 0x5B;
const _closeArray = 0x5D;
const _quote = 0x22;
const _backslash = 0x5C;
const _unicodeEscape = 0x75;
const _pad = 0x3D;

/// The value of the hexadecimal digit [c], or -1.
int _hexDigit(int c) => switch (c) {
  >= 0x30 && <= 0x39 => c - 0x30,
  >= 0x41 && <= 0x46 => c - 0x41 + 10,
  >= 0x61 && <= 0x66 => c - 0x61 + 10,
  _ => -1,
};

/// The byte the JSON escape `\` + [c] stands for, or -1.
int _escaped(int c) => switch (c) {
  _quote || _backslash || 0x2F => c,
  0x62 => 0x08,
  0x66 => 0x0C,
  0x6E => 0x0A,
  0x72 => 0x0D,
  0x74 => 0x09,
  _ => -1,
};

/// The six bits of [c] in the standard base64 alphabet, or -1.
int _base64Value(int c) => switch (c) {
  >= 0x41 && <= 0x5A => c - 0x41,
  >= 0x61 && <= 0x7A => c - 0x61 + 26,
  >= 0x30 && <= 0x39 => c - 0x30 + 52,
  0x2B => 62,
  0x2F => 63,
  _ => -1,
};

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
    if (bytes == null) throw _notCanonical();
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

HostCallError _notCanonical() =>
    _invalid('the bytes are not canonical standard base64');

HostCallError _invalid(String message) =>
    HostCallError('plugin-fault', message, reason: 'invalid-argument');

/// The one argument of [member].
Object? _only(String member, List<Object?> args) {
  if (args.length != 1) throw _invalid('$member takes 1 argument');
  return args.single;
}
