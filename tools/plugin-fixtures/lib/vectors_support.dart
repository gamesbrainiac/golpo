/// Shared helpers of the language-neutral vector writers (task PLG-120).
///
/// The vectors are plain data. Everything here only builds that data: the
/// expected verdicts are written by hand next to each input from the spec
/// (`openspec/changes/add-plugin-runtime/specs/plugin-package/spec.md`), never
/// computed by running the code under test.
library;

import 'dart:convert';

/// Version of the vector file format. Bump it when a schema changes.
const vectorFormat = 1;

/// A byte string described without binary data, see `vectors/README.md`
/// ("Content objects"). Exactly one of [text], [base64Bytes] and [json] is
/// given; the bytes are padded with [padByte] (default a space) to [padTo].
class Content {
  const Content.text(String this.text, {this.padTo, this.padByte})
    : base64Bytes = null,
      json = null;

  const Content.base64(String this.base64Bytes, {this.padTo, this.padByte})
    : text = null,
      json = null;

  const Content.json(this.json, {this.padTo, this.padByte})
    : text = null,
      base64Bytes = null;

  /// Raw bytes, as base64.
  factory Content.bytes(List<int> bytes, {int? padTo, int? padByte}) =>
      Content.base64(base64.encode(bytes), padTo: padTo, padByte: padByte);

  final String? text;
  final String? base64Bytes;
  final Object? json;
  final int? padTo;
  final int? padByte;

  Map<String, Object?> toJson() => {
    if (text != null) 'text': text,
    if (base64Bytes != null) 'base64': base64Bytes,
    if (json != null) 'json': json,
    'padTo': ?padTo,
    'padByte': ?padByte,
  };
}

/// One expected error: a code and, where the host reports one, a field.
typedef Err = (String code, String? field);

Map<String, Object?> errorJson(Err e) => {
  'code': e.$1,
  if (e.$2 != null) 'field': e.$2,
};

/// Expected verdict of a rejection: the full error list, the first of which
/// is repeated as `code` and `field`.
Map<String, Object?> rejected(List<Err> errors) => {
  'ok': false,
  'code': errors.first.$1,
  if (errors.first.$2 != null) 'field': errors.first.$2,
  'errors': [for (final e in errors) errorJson(e)],
};

/// 64 lowercase hex digits for hashes that are never checked.
final dummySha256 = '0123456789abcdef' * 4;

/// A deep copy of a JSON value, so cases can edit their own manifest.
Object? deepCopy(Object? v) => jsonDecode(jsonEncode(v));
