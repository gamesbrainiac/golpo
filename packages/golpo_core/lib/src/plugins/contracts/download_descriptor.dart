/// Download descriptors and content keys (task 4.3; plugin-host-api spec,
/// "Download descriptor contract" and "Content-key descriptors").
///
/// ```text
/// getDownload result  { files, chapters?, contentKey?, expiresAt? }
/// file                { url, sizeBytes, mimeType, sha256?, headers?, iv? }
/// contentKey          { scheme, key, iv?, perFile? }
/// ```
///
/// The descriptor says what the host downloads and decrypts on a plugin's
/// word, so it is all or nothing: every problem below rejects the whole
/// descriptor (a partial book is worse than an error). The one exception is
/// `chapters`, display metadata that never affects a transfer: an invalid
/// list is dropped with an issue, as in details. Unknown fields are ignored
/// everywhere (the host never executes or interprets them).
///
/// * `files`: a list of 1..`ContractLimits.maxDownloadFiles` objects, in
///   playback order. Each `url` is HTTPS on the plugin's allowlist (see
///   `checkContractUrl`; off-allowlist is `url-not-allowed`), and no two
///   files share a URL. `sizeBytes` is an integer from 1 (17 for
///   `aes-256-gcm`, which appends a 16 byte tag) to
///   `ContractLimits.maxDownloadBytes`, and all sizes together stay within
///   that bound too; it counts the transferred (cipher) bytes. `mimeType` is
///   `type/subtype` (RFC 6838 token characters, no parameters), kept in
///   lower case. `sha256`, when present, is exactly 64 hex digits of the
///   transferred bytes, kept in lower case. `headers`, when present, is an
///   object of at most `ContractLimits.maxDownloadHeaders` string values
///   with token names (RFC 9110) and visible-ASCII values with inner spaces
///   only; names are kept in lower case and must be unique ignoring case;
///   the host-owned [forbiddenDownloadHeaders] and every `proxy-*` name are
///   refused (`forbidden-header`).
/// * `contentKey`: absent or null means the files are plain. Otherwise
///   `scheme` must be exactly (case-sensitive) one of
///   [ContentKeyScheme.values]; a missing, non-string or other scheme is
///   rejected with fault reason `unsupported-cipher`, and so is a content
///   key that is, or holds, a value that is not JSON data (such as a
///   function). Everything else is `invalid-descriptor`. `key` and every IV
///   are standard base64 (RFC 4648 section 4: `+` and `/`, `=` padding
///   required) in canonical form (no whitespace, no other characters, zero
///   trailing bits), of exactly [ContentKeyScheme.keyLength] and
///   [ContentKeyScheme.ivLength] bytes. One key serves the whole book. With
///   `perFile: true` every file carries its own `iv` and `contentKey.iv`
///   must be absent; otherwise `contentKey.iv` is required and no file may
///   carry one. An `iv` on a file of a plain descriptor is refused too (the
///   plugin expects decryption the host would not do). There is no implied
///   or all-zero default IV.
/// * `expiresAt`: an RFC 3339 timestamp (`parseContractTimestamp`). One
///   already in the past is accepted: the downloader refreshes the
///   descriptor first (`DownloadDescriptor.needsRefresh`).
///
/// Issue and rejection paths name fields and indexes only (`files[3].url`,
/// `files[0].headers[2]`), never plugin text, and never key material.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'book_details.dart';
import 'contract_equality.dart';
import 'contract_limits.dart';
import 'contract_reader.dart';
import 'contract_result.dart';
import 'contract_text.dart';

/// The host-implemented ciphers a content key may name.
enum ContentKeyScheme {
  aes128Ctr('aes-128-ctr', keyLength: 16, ivLength: 16, tagLength: 0),
  aes256Ctr('aes-256-ctr', keyLength: 32, ivLength: 16, tagLength: 0),
  aes256Gcm('aes-256-gcm', keyLength: 32, ivLength: 12, tagLength: 16);

  const ContentKeyScheme(
    this.wireName, {
    required this.keyLength,
    required this.ivLength,
    required this.tagLength,
  });

  /// The `scheme` string a plugin sends.
  final String wireName;

  /// Key length in bytes.
  final int keyLength;

  /// IV length in bytes: the full 16 byte initial counter block for CTR
  /// (big-endian increment over all 128 bits), the 12 byte nonce for GCM.
  final int ivLength;

  /// Authentication tag length in bytes, appended to each file's
  /// ciphertext; 0 for CTR.
  final int tagLength;

  bool get isAuthenticated => tagLength > 0;

  /// The scheme named exactly [wireName], or null.
  static ContentKeyScheme? fromWireName(String wireName) {
    for (final s in values) {
      if (s.wireName == wireName) return s;
    }
    return null;
  }
}

Uint8List _frozenBytes(List<int> bytes) =>
    Uint8List.fromList(bytes).asUnmodifiableView();

bool _areBytes(List<int> bytes) => bytes.every((b) => b >= 0 && b <= 255);

/// A validated content key. Its bytes are unmodifiable copies; `toString`
/// and `hashCode` never reveal them, and no error message names them.
final class ContentKey {
  /// Throws [ArgumentError] (naming only lengths) when [key] or [iv] do not
  /// fit [scheme], or when [perFile] is set together with a book [iv].
  factory ContentKey({
    required ContentKeyScheme scheme,
    required List<int> key,
    List<int>? iv,
    bool perFile = false,
  }) {
    if (key.length != scheme.keyLength || !_areBytes(key)) {
      throw ArgumentError(
        'a ${scheme.wireName} key must be ${scheme.keyLength} bytes',
        'key',
      );
    }
    if (perFile) {
      if (iv != null) {
        throw ArgumentError('a per-file content key has no book IV', 'iv');
      }
    } else if (iv == null || iv.length != scheme.ivLength || !_areBytes(iv)) {
      throw ArgumentError(
        'a ${scheme.wireName} IV must be ${scheme.ivLength} bytes',
        'iv',
      );
    }
    return ContentKey._(
      scheme,
      _frozenBytes(key),
      iv == null ? null : _frozenBytes(iv),
      perFile,
    );
  }

  ContentKey._(this.scheme, this.key, this.iv, this.perFile);

  final ContentKeyScheme scheme;

  /// Unmodifiable, [ContentKeyScheme.keyLength] bytes. Secret.
  final Uint8List key;

  /// The book-wide IV, unmodifiable; null when [perFile] (each
  /// `DownloadFile.iv` then holds one). Treated as secret too.
  final Uint8List? iv;

  /// Whether every file carries its own IV under this one key.
  final bool perFile;

  /// Not constant-time (see `bytesEqual`): for tests and for comparing a
  /// refreshed descriptor with the stored one, never against plugin input
  /// used as an oracle.
  @override
  bool operator ==(Object other) =>
      other is ContentKey &&
      other.scheme == scheme &&
      other.perFile == perFile &&
      bytesEqual(other.key, key) &&
      bytesEqual(other.iv, iv);

  /// Depends on the scheme and mode only, never on key bytes.
  @override
  int get hashCode => Object.hash(scheme, perFile);

  @override
  String toString() =>
      'ContentKey(${scheme.wireName}, key: [redacted], '
      'iv: ${perFile ? 'per file' : '[redacted]'})';
}

/// One file of a download descriptor.
final class DownloadFile {
  /// Copies [headers] and [iv] into unmodifiable values.
  factory DownloadFile({
    required Uri url,
    required int sizeBytes,
    required String mimeType,
    String? sha256,
    Map<String, String> headers = const {},
    List<int>? iv,
    bool secretBearing = false,
  }) => DownloadFile._(
    url,
    sizeBytes,
    mimeType,
    sha256,
    Map.unmodifiable(headers),
    iv == null ? null : _frozenBytes(iv),
    secretBearing,
  );

  DownloadFile._(
    this.url,
    this.sizeBytes,
    this.mimeType,
    this.sha256,
    this.headers,
    this.iv,
    this.secretBearing,
  );

  /// Whether [url] contains a value registered as a secret of the plugin
  /// (add-librivox-debrid design D11). Set by the plugin host's gateway when
  /// it accepts the descriptor, never by a plugin (the descriptor reader
  /// always leaves it false). A marked file is transferred with its
  /// allowlist narrowed to the patterns under [url]'s registrable domain
  /// (`DomainAllowlist.narrowedToDomainOf`). Held in memory only.
  final bool secretBearing;

  /// This file with [secretBearing] set; every other field is the same.
  DownloadFile markedSecretBearing() => secretBearing
      ? this
      : DownloadFile._(url, sizeBytes, mimeType, sha256, headers, iv, true);

  /// HTTPS on the plugin's allowlist, normalised host, no fragment. May
  /// carry signed query tokens: treat as secret in logs.
  final Uri url;

  /// Bytes to transfer (ciphertext and tag when encrypted).
  final int sizeBytes;

  /// Lower-case `type/subtype`.
  final String mimeType;

  /// Lower-case hex SHA-256 of the transferred bytes, when given.
  final String? sha256;

  /// Lower-case header names to the values the plugin asked for. The values
  /// are credentials: keep them out of logs and the database.
  final Map<String, String> headers;

  /// This file's IV when the content key is per file. Secret.
  final Uint8List? iv;

  @override
  bool operator ==(Object other) =>
      other is DownloadFile &&
      other.url == url &&
      other.sizeBytes == sizeBytes &&
      other.mimeType == mimeType &&
      other.sha256 == sha256 &&
      mapsEqual(other.headers, headers) &&
      bytesEqual(other.iv, iv) &&
      other.secretBearing == secretBearing;

  @override
  int get hashCode => Object.hash(url, sizeBytes, mimeType, sha256);

  /// Host and size only: the path and query may hold signed tokens, and
  /// headers and IV are secret.
  @override
  String toString() => 'DownloadFile(${url.host}, $sizeBytes bytes)';
}

/// Validated `getDownload` result.
final class DownloadDescriptor {
  /// Copies [files] and [chapters] into unmodifiable lists.
  factory DownloadDescriptor({
    required List<DownloadFile> files,
    List<PluginChapter> chapters = const [],
    ContentKey? contentKey,
    DateTime? expiresAt,
  }) => DownloadDescriptor._(
    List.unmodifiable(files),
    List.unmodifiable(chapters),
    contentKey,
    expiresAt?.toUtc(),
  );

  DownloadDescriptor._(
    this.files,
    this.chapters,
    this.contentKey,
    this.expiresAt,
  );

  /// In playback order; never empty when validated.
  final List<DownloadFile> files;
  final List<PluginChapter> chapters;

  /// Null for plain files.
  final ContentKey? contentKey;

  /// UTC, when the file URLs stop working.
  final DateTime? expiresAt;

  bool get isEncrypted => contentKey != null;

  /// Sum of every file's `sizeBytes`.
  int get totalBytes => files.fold(0, (sum, f) => sum + f.sizeBytes);

  /// The IV to decrypt file [index] with, or null for a plain descriptor.
  Uint8List? ivForFile(int index) {
    final key = contentKey;
    if (key == null) return null;
    return key.perFile ? files[index].iv : key.iv;
  }

  /// Whether `getDownload` must be called again before transferring at
  /// [now]: `expiresAt` is past or within
  /// `ContractLimits.descriptorRefreshMargin`.
  bool needsRefresh(DateTime now) {
    final expires = expiresAt;
    if (expires == null) return false;
    return !now
        .toUtc()
        .add(ContractLimits.descriptorRefreshMargin)
        .isBefore(expires);
  }

  @override
  bool operator ==(Object other) =>
      other is DownloadDescriptor &&
      listsEqual(other.files, files) &&
      listsEqual(other.chapters, chapters) &&
      other.contentKey == contentKey &&
      other.expiresAt == expiresAt;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(files),
    Object.hashAll(chapters),
    contentKey,
    expiresAt,
  );

  @override
  String toString() =>
      'DownloadDescriptor(${files.length} files, '
      '${contentKey?.scheme.wireName ?? 'plain'})';

  /// This descriptor with every file whose URL [carriesSecret] marked
  /// [DownloadFile.secretBearing] (add-librivox-debrid design D11). A file
  /// already marked stays marked; nothing is ever unmarked. Returns this
  /// descriptor itself when no file changes.
  DownloadDescriptor markSecretBearingFiles(
    bool Function(Uri url) carriesSecret,
  ) {
    final marked = [
      for (final f in files)
        f.secretBearing || !carriesSecret(f.url) ? f : f.markedSecretBearing(),
    ];
    var changed = false;
    for (var i = 0; i < files.length; i++) {
      if (!identical(marked[i], files[i])) changed = true;
    }
    if (!changed) return this;
    return DownloadDescriptor._(
      List.unmodifiable(marked),
      chapters,
      contentKey,
      expiresAt,
    );
  }
}

/// Request headers a descriptor may not ask for (lower case), besides every
/// `proxy-*` name: those `host.fetch` owns (`Host`, framing, hop-by-hop,
/// `Accept-Encoding`) and those the downloader owns for resume and
/// verification (`Range` and the conditional headers). `Authorization`,
/// `Cookie` and `User-Agent` are allowed; they go to the file's own host
/// only.
const Set<String> forbiddenDownloadHeaders = {
  'accept-encoding',
  'connection',
  'content-length',
  'expect',
  'host',
  'http2-settings',
  'if-match',
  'if-modified-since',
  'if-none-match',
  'if-range',
  'if-unmodified-since',
  'keep-alive',
  'range',
  'te',
  'trailer',
  'transfer-encoding',
  'upgrade',
};

typedef _KeyOutcome = ({ContentKey? key, ContractRejection? rejection});
typedef _BytesOutcome = ({Uint8List? bytes, ContractReason? reason});

/// Validates the result of `getDownload` (rules in the library comment).
/// Never throws.
ContractResult<DownloadDescriptor> validateDownloadDescriptor(
  Object? json,
  ContractContext context,
) {
  ContractResult<DownloadDescriptor> reject(
    ContractReason reason,
    String path,
  ) => ContractRejected(
    ContractRejection(reason, path, faultReason: invalidDescriptorReason),
  );

  final r = ObjectReader.of(json, '');
  if (r == null) {
    return reject(
      json == null ? ContractReason.missingField : ContractReason.notAnObject,
      '',
    );
  }

  // The cipher decision comes first, so a custom scheme always reports
  // `unsupported-cipher`, whatever else is wrong.
  ContentKey? key;
  final rawKey = r.raw('contentKey');
  if (rawKey != null) {
    final out = _readContentKey(rawKey);
    final rejection = out.rejection;
    if (rejection != null) return ContractRejected(rejection);
    key = out.key;
  }

  final rawFiles = r.raw('files');
  if (rawFiles == null) return reject(ContractReason.missingField, 'files');
  if (rawFiles is! List) return reject(ContractReason.notAList, 'files');
  if (rawFiles.isEmpty) return reject(ContractReason.empty, 'files');
  if (rawFiles.length > ContractLimits.maxDownloadFiles) {
    return reject(ContractReason.tooMany, 'files');
  }
  final files = <DownloadFile>[];
  final urls = <String>{};
  var total = 0;
  for (var i = 0; i < rawFiles.length; i++) {
    final f = ObjectReader.of(rawFiles[i], 'files[$i]', index: i);
    if (f == null) return reject(ContractReason.notAnObject, 'files[$i]');
    final file = _readFile(f, context, key);
    final fatal = f.fatal ?? (f.issues.isEmpty ? null : f.issues.first);
    if (file == null || fatal != null) {
      return reject(
        fatal?.reason ?? ContractReason.wrongType,
        fatal?.path ?? 'files[$i]',
      );
    }
    if (!urls.add(file.url.toString())) {
      return reject(ContractReason.duplicateId, 'files[$i].url');
    }
    total += file.sizeBytes;
    if (total > ContractLimits.maxDownloadBytes) {
      return reject(ContractReason.outOfRange, 'files[$i].sizeBytes');
    }
    files.add(file);
  }

  DateTime? expiresAt;
  final rawExpiry = r.raw('expiresAt');
  if (rawExpiry != null) {
    if (rawExpiry is! String) {
      return reject(ContractReason.wrongType, 'expiresAt');
    }
    expiresAt = parseContractTimestamp(rawExpiry);
    if (expiresAt == null) {
      return reject(ContractReason.invalidDate, 'expiresAt');
    }
  }

  final chapters = readChapters(r);
  final log = IssueLog()..addAll(r.issues);
  return log.accept(
    DownloadDescriptor(
      files: files,
      chapters: chapters,
      contentKey: key,
      expiresAt: expiresAt,
    ),
  );
}

/// Whether [value] is decoded JSON data (not a function or other object).
bool _isJsonData(Object? value) =>
    value == null ||
    value is String ||
    value is num ||
    value is bool ||
    value is List ||
    value is Map;

_KeyOutcome _readContentKey(Object raw) {
  _KeyOutcome fail(
    ContractReason reason,
    String path, {
    String fault = invalidDescriptorReason,
  }) => (
    key: null,
    rejection: ContractRejection(reason, path, faultReason: fault),
  );

  if (!_isJsonData(raw) || (raw is Map && !raw.values.every(_isJsonData))) {
    return fail(
      ContractReason.wrongType,
      'contentKey',
      fault: unsupportedCipherReason,
    );
  }
  final k = ObjectReader.of(raw, 'contentKey');
  if (k == null) return fail(ContractReason.notAnObject, 'contentKey');

  final rawScheme = k.raw('scheme');
  final scheme = rawScheme is String
      ? ContentKeyScheme.fromWireName(rawScheme)
      : null;
  if (scheme == null) {
    return fail(
      rawScheme == null
          ? ContractReason.missingField
          : rawScheme is String
          ? ContractReason.unknownValue
          : ContractReason.wrongType,
      'contentKey.scheme',
      fault: unsupportedCipherReason,
    );
  }

  final rawPerFile = k.raw('perFile');
  if (rawPerFile != null && rawPerFile is! bool) {
    return fail(ContractReason.wrongType, 'contentKey.perFile');
  }
  final perFile = rawPerFile == true;

  final keyBytes = _bytesField(k.raw('key'), scheme.keyLength);
  final keyProblem = keyBytes.reason;
  if (keyProblem != null) return fail(keyProblem, 'contentKey.key');

  Uint8List? iv;
  final rawIv = k.raw('iv');
  if (perFile) {
    if (rawIv != null) {
      return fail(ContractReason.unexpectedField, 'contentKey.iv');
    }
  } else {
    final ivBytes = _bytesField(rawIv, scheme.ivLength);
    final ivProblem = ivBytes.reason;
    if (ivProblem != null) return fail(ivProblem, 'contentKey.iv');
    iv = ivBytes.bytes;
  }
  return (
    key: ContentKey(
      scheme: scheme,
      key: keyBytes.bytes!,
      iv: iv,
      perFile: perFile,
    ),
    rejection: null,
  );
}

_BytesOutcome _bytesField(Object? value, int length) {
  if (value == null) return (bytes: null, reason: ContractReason.missingField);
  if (value is! String) return (bytes: null, reason: ContractReason.wrongType);
  return decodeContentKeyBytes(value, length);
}

final _base64Text = RegExp(
  r'^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$',
);

/// Decodes [text] as canonical, padded, standard-alphabet base64 of exactly
/// [length] bytes: `too-long` beyond 64 characters, `invalid-encoding` for
/// any other alphabet, missing or extra padding, whitespace or non-zero
/// trailing bits, `out-of-range` for a valid encoding of another length.
/// The returned bytes are unmodifiable. Canonical form means the text a
/// plugin sent is exactly `base64.encode(bytes)`, so registering the bytes
/// with the log redactor also covers the string as delivered.
({Uint8List? bytes, ContractReason? reason}) decodeContentKeyBytes(
  String text,
  int length,
) {
  if (text.length > ContractLimits.maxBase64Chars) {
    return (bytes: null, reason: ContractReason.tooLong);
  }
  if (!_base64Text.hasMatch(text)) {
    return (bytes: null, reason: ContractReason.invalidEncoding);
  }
  final List<int> decoded;
  try {
    decoded = base64.decode(text);
  } on FormatException {
    return (bytes: null, reason: ContractReason.invalidEncoding);
  }
  if (base64.encode(decoded) != text) {
    return (bytes: null, reason: ContractReason.invalidEncoding);
  }
  if (decoded.length != length) {
    return (bytes: null, reason: ContractReason.outOfRange);
  }
  return (bytes: _frozenBytes(decoded), reason: null);
}

/// Reads one file; failures land in `f.fatal`.
DownloadFile? _readFile(
  ObjectReader f,
  ContractContext context,
  ContentKey? key,
) {
  final url = f.url('url', allowlist: context.allowlist, required: true);
  final size = f.integer(
    'sizeBytes',
    min: 1 + (key?.scheme.tagLength ?? 0),
    max: ContractLimits.maxDownloadBytes,
    required: true,
  );
  final mimeType = _mimeType(f);
  final sha256 = readSha256(f);
  final headers = readDownloadHeaders(f);
  final iv = _fileIv(f, key);
  if (f.fatal != null ||
      url == null ||
      size == null ||
      mimeType == null ||
      headers == null) {
    return null;
  }
  return DownloadFile(
    url: url,
    sizeBytes: size,
    mimeType: mimeType,
    sha256: sha256,
    headers: headers,
    iv: iv,
  );
}

const _tokenChars = r"[!#$%&'*+\-.^_`|~0-9A-Za-z]";
final _mimeTypeText = RegExp(
  r'^[A-Za-z0-9][A-Za-z0-9!#$&^_.+-]*/[A-Za-z0-9][A-Za-z0-9!#$&^_.+-]*$',
);
final _headerName = RegExp('^$_tokenChars+\$');
final _headerValue = RegExp(r'^[\x21-\x7E](?:[\x20-\x7E]*[\x21-\x7E])?$');
final _sha256Hex = RegExp(r'^[0-9A-Fa-f]{64}$');

String? _mimeType(ObjectReader f) {
  final v = f.raw('mimeType');
  if (v == null) {
    f.failField('mimeType', ContractReason.missingField);
    return null;
  }
  if (v is! String) {
    f.failField('mimeType', ContractReason.wrongType);
    return null;
  }
  if (v.length > ContractLimits.mimeTypeMaxLength) {
    f.failField('mimeType', ContractReason.tooLong);
    return null;
  }
  if (!_mimeTypeText.hasMatch(v)) {
    f.failField('mimeType', ContractReason.unknownValue);
    return null;
  }
  return v.toLowerCase();
}

String? readSha256(ObjectReader f) {
  final v = f.raw('sha256');
  if (v == null) return null;
  if (v is! String) {
    f.failField('sha256', ContractReason.wrongType);
    return null;
  }
  if (v.length != 64 || !_sha256Hex.hasMatch(v)) {
    f.failField('sha256', ContractReason.invalidEncoding);
    return null;
  }
  return v.toLowerCase();
}

/// The validated headers (empty when absent), or null after a failure; shared
/// with the text descriptor.
Map<String, String>? readDownloadHeaders(ObjectReader f) {
  final v = f.raw('headers');
  if (v == null) return const {};
  final map = asJsonObject(v);
  if (map == null) {
    f.failField('headers', ContractReason.wrongType);
    return null;
  }
  if (map.length > ContractLimits.maxDownloadHeaders) {
    f.failField('headers', ContractReason.tooMany);
    return null;
  }
  final out = <String, String>{};
  var j = 0;
  for (final MapEntry(:key, :value) in map.entries) {
    final path = 'headers[$j]';
    j++;
    final name = key as String;
    final problem = _headerProblem(name, value);
    if (problem != null) {
      f.failField(path, problem);
      return null;
    }
    final lower = name.toLowerCase();
    if (out.containsKey(lower)) {
      f.failField(path, ContractReason.duplicateId);
      return null;
    }
    out[lower] = value as String;
  }
  return out;
}

ContractReason? _headerProblem(String name, Object? value) {
  if (name.isEmpty) return ContractReason.empty;
  if (name.length > ContractLimits.downloadHeaderNameMaxLength) {
    return ContractReason.tooLong;
  }
  if (!_headerName.hasMatch(name)) return ContractReason.invalidEncoding;
  final lower = name.toLowerCase();
  if (forbiddenDownloadHeaders.contains(lower) || lower.startsWith('proxy-')) {
    return ContractReason.forbiddenHeader;
  }
  if (value == null) return ContractReason.missingField;
  if (value is! String) return ContractReason.wrongType;
  if (value.isEmpty) return ContractReason.empty;
  if (value.length > ContractLimits.downloadHeaderValueMaxLength) {
    return ContractReason.tooLong;
  }
  if (!_headerValue.hasMatch(value)) return ContractReason.invalidEncoding;
  return null;
}

Uint8List? _fileIv(ObjectReader f, ContentKey? key) {
  final v = f.raw('iv');
  if (key == null || !key.perFile) {
    if (v != null) f.failField('iv', ContractReason.unexpectedField);
    return null;
  }
  final out = _bytesField(v, key.scheme.ivLength);
  final problem = out.reason;
  if (problem != null) {
    f.failField('iv', problem);
    return null;
  }
  return out.bytes;
}
