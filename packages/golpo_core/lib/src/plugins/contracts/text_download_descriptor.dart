/// The `getTextDownload` result (task 4.15; plugin-host-api spec, "Text
/// download descriptor contract").
///
/// ```text
/// getTextDownload result  { file, format, expiresAt? }
/// file                    { url, sizeBytes?, sha256?, headers? }
/// ```
///
/// Like an audio descriptor it is all or nothing: every problem rejects the
/// whole descriptor with fault reason `invalid-descriptor`. Unknown fields
/// are ignored, except where a rule below says a field's presence rejects.
///
/// * `contentKey`: texts are never encrypted (DRM-protected ebooks are
///   unsupported). Any non-null value, whatever its type (`{}`, `''`,
///   `false`, `0`, a key object), rejects with `content-key-not-allowed`
///   and is never read; null counts as absent. This is checked first.
/// * `file`: one object. The multi-file shape is refused: a `files` key with
///   a non-null value rejects (`too-many` for a list of more than one entry,
///   `unexpected-field` otherwise, also when `file` is given too). `url` is
///   HTTPS on the plugin's allowlist (`checkContractUrl`). `sizeBytes` is
///   optional as in the spec; when given it is an integer from 1 to
///   `ContractLimits.maxTextDownloadBytes` (`wrong-type` or `out-of-range`
///   otherwise). `sha256` (64 hex digits, kept in lower case) and `headers`
///   follow the audio rules, including `forbidden-header`.
/// * `format`: required, exactly one of [TextFormat.values] (`unknown-value`
///   otherwise; a non-string is `wrong-type`). With a requested format given
///   it must equal it, else `format-mismatch`.
/// * `expiresAt`: RFC 3339 (`parseContractTimestamp`); a past one is
///   accepted and means the host refreshes first ([needsRefresh]).
///
/// Paths name fields only (`file.url`, `file.headers[0]`), never plugin text.
library;

import 'contract_equality.dart';
import 'contract_limits.dart';
import 'contract_reader.dart';
import 'contract_result.dart';
import 'contract_text.dart';
import 'download_descriptor.dart';
import 'text_item.dart';

/// The one file of a text download.
final class TextDownloadFile {
  /// Copies [headers] into an unmodifiable map.
  TextDownloadFile({
    required this.url,
    this.sizeBytes,
    this.sha256,
    Map<String, String> headers = const {},
  }) : headers = Map.unmodifiable(headers);

  /// HTTPS on the plugin's allowlist, normalised host, no fragment. May carry
  /// signed query tokens: treat as secret in logs.
  final Uri url;

  /// Declared bytes, `1..ContractLimits.maxTextDownloadBytes`; null when the
  /// plugin did not say.
  final int? sizeBytes;

  /// Lower-case hex SHA-256 of the file, when given.
  final String? sha256;

  /// Lower-case header names to values the plugin asked for. Credentials:
  /// keep out of logs.
  final Map<String, String> headers;

  @override
  bool operator ==(Object other) =>
      other is TextDownloadFile &&
      other.url == url &&
      other.sizeBytes == sizeBytes &&
      other.sha256 == sha256 &&
      mapsEqual(other.headers, headers);

  @override
  int get hashCode => Object.hash(url, sizeBytes, sha256);

  /// Host and size only (path, query and headers may be secret).
  @override
  String toString() => 'TextDownloadFile(${url.host}, $sizeBytes bytes)';
}

/// Validated `getTextDownload` result. It has no content key by design.
final class TextDownloadDescriptor {
  TextDownloadDescriptor({
    required this.file,
    required this.format,
    DateTime? expiresAt,
  }) : expiresAt = expiresAt?.toUtc();

  final TextDownloadFile file;
  final TextFormat format;

  /// UTC, when the file URL stops working.
  final DateTime? expiresAt;

  /// Whether `getTextDownload` must be called again before transferring at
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
      other is TextDownloadDescriptor &&
      other.file == file &&
      other.format == format &&
      other.expiresAt == expiresAt;

  @override
  int get hashCode => Object.hash(file, format, expiresAt);

  @override
  String toString() => 'TextDownloadDescriptor(${format.wireName}, $file)';
}

/// Validates the result of `getTextDownload` (rules in the library comment).
/// [requested] is the format the host asked for; when given the descriptor's
/// `format` must equal it. Never throws.
ContractResult<TextDownloadDescriptor> validateTextDownloadDescriptor(
  Object? json,
  ContractContext context, {
  TextFormat? requested,
}) {
  ContractResult<TextDownloadDescriptor> reject(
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
  if (r.raw('contentKey') != null) {
    return reject(ContractReason.contentKeyNotAllowed, 'contentKey');
  }
  final rawFiles = r.raw('files');
  if (rawFiles != null) {
    return reject(
      rawFiles is List && rawFiles.length > 1
          ? ContractReason.tooMany
          : ContractReason.unexpectedField,
      'files',
    );
  }

  final rawFile = r.raw('file');
  if (rawFile == null) return reject(ContractReason.missingField, 'file');
  final f = ObjectReader.of(rawFile, 'file');
  if (f == null) return reject(ContractReason.notAnObject, 'file');
  final file = _readFile(f, context);
  final problem = f.fatal ?? (f.issues.isEmpty ? null : f.issues.first);
  if (file == null || problem != null) {
    return reject(
      problem?.reason ?? ContractReason.wrongType,
      problem?.path ?? 'file',
    );
  }

  final rawFormat = r.raw('format');
  if (rawFormat == null) return reject(ContractReason.missingField, 'format');
  if (rawFormat is! String) return reject(ContractReason.wrongType, 'format');
  final format = TextFormat.fromWireName(rawFormat);
  if (format == null) return reject(ContractReason.unknownValue, 'format');
  if (requested != null && format != requested) {
    return reject(ContractReason.formatMismatch, 'format');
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

  return ContractAccepted(
    TextDownloadDescriptor(file: file, format: format, expiresAt: expiresAt),
  );
}

TextDownloadFile? _readFile(ObjectReader f, ContractContext context) {
  final url = f.url('url', allowlist: context.allowlist, required: true);
  final size = f.integer(
    'sizeBytes',
    min: 1,
    max: ContractLimits.maxTextDownloadBytes,
  );
  final sha256 = readSha256(f);
  final headers = readDownloadHeaders(f);
  if (f.fatal != null || url == null || headers == null) return null;
  return TextDownloadFile(
    url: url,
    sizeBytes: size,
    sha256: sha256,
    headers: headers,
  );
}
