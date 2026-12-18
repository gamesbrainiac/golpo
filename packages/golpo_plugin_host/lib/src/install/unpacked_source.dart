/// The unpacked-source adapter (task 1.14 of add-plugin-runtime; design D15;
/// plugin-package spec, "Unpacked package form", "Unpacked bundle
/// reference", "Unpacked form size limits").
///
/// An unpacked package is a `manifest.json` on a web host plus the files it
/// names beside it: the bundle (`bundle.file`), an optional icon
/// (`icon.file`) and an optional detached `signature`. [UnpackedSource]
/// fetches them through an injected [UnpackedFileFetcher] and writes them
/// into a fresh staging directory exactly as [ArchiveReader] would stage an
/// archive holding the same files: same file names (the manifest's names,
/// never anything from the remote URLs), same order (manifest, bundle, icon,
/// signature), same [StagedPackage] metadata and the same [PackageException]
/// diagnostics, because both use the rules of `package_staging.dart`.
/// Everything after staging (verification, trust, consent, commit) is the
/// archive's code path.
///
/// Everything the host sends is hostile. In order:
///
/// 1. The manifest is requested at the manifest URL and read into memory,
///    refused past [maxManifestBytes] (`package.too-large`). Not found is
///    `package.unreadable` naming `manifest.json`, as for an archive without
///    one. Its bundle and icon names are read with the strict JSON reader.
/// 2. The bundle name must be a single flat file name ending in `.js`
///    (the archive's rule: `[A-Za-z0-9][A-Za-z0-9._-]*`, at most
///    [maxPackageFileNameLength] characters). A name that is not is
///    `package.bundle-other-host` when it carries an authority (a host, as a
///    WHATWG URL parser would read it: `https://h/`, `//h/`, `\\h\`,
///    `http:h`, ...) whose origin (scheme, host as the app compares hosts,
///    port) differs from the manifest's, and `package.bundle-path-invalid`
///    otherwise (absolute same-origin URLs, other schemes such as `data:`
///    or `javascript:`, `/`, `\`, `..` in any spelling, percent-encoding,
///    queries, fragments, control, bidirectional or non-ASCII characters,
///    empty or over-long names). An icon name is held to the archive's icon
///    rule and fails with `manifest.invalid-field` as in an archive. Nothing
///    is fetched for a rejected name.
/// 3. Each accepted name is resolved against the manifest URL with
///    [Uri.resolve], and the result is checked independently: `https`, the
///    manifest's host and port, no user info, query or fragment, and a path
///    that is the manifest's directory followed by the name.
/// 4. The bundle, icon and signature are requested in that order and
///    streamed into staging under one budget of [maxPackageBytes] for the
///    four files together, the icon also under [maxIconBytes] and the
///    signature under [maxSignatureBytes]. Reading stops at the first chunk
///    that would pass a limit and the response is cancelled; a declared
///    length is only used to refuse early, never trusted to accept. Not
///    found is `package.bundle-missing` for the bundle and
///    `manifest.invalid-field` (`icon.file`) for the icon, as in an archive.
///    For the signature only not found (HTTP 404 or 410, or a release
///    without a `signature` asset) means unsigned (design D9, task 1.19);
///    every other outcome (a timeout, no network, any other status, a
///    refused redirect, a body past the signature limit, a broken body) is
///    `package.signature-unavailable` (a signature that the adapter itself
///    cuts off at the shared budget is `package.too-large`, as for any
///    file), and the staging is removed before the error is raised, so
///    nothing is kept and the package is never shown as unverified.
/// 5. Redirects are followed by the fetcher under the package-fetch rules of
///    design D14 (HTTPS and private-address checks at every hop), which allow
///    another host because release assets redirect to a download host. The
///    adapter re-checks what the fetcher reports: the final URL must be
///    HTTPS with a host and no user info, after at most [fetchMaxRedirects]
///    redirects; anything else is a refused redirect. Trust never comes from
///    the URL: the hashes and signature are checked on the staged bytes.
///
/// A required file (manifest, bundle, icon) that cannot be fetched for a
/// reason other than not found raises [UnpackedFetchException] (the
/// manifest-link task maps it to "could not be reached"); cancellation
/// raises [UnpackedStagingCancelled]. On every failure the staging directory
/// is removed, so nothing is left behind. The adapter is refused with
/// `package.unpacked-disabled` in App Store-safe mode before any request.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';
import 'archive_reader.dart';
import 'installer.dart' show InstallCancellation;
import 'package_integrity.dart' show hexOf;
import 'package_staging.dart';

/// What an [UnpackedFileFetcher] got for one URL.
sealed class UnpackedFetchResult {
  const UnpackedFetchResult();
}

/// A response with a body (any 2xx status; the content type is ignored).
final class FetchedFile extends UnpackedFetchResult {
  FetchedFile({
    required this.finalUrl,
    required this.body,
    this.redirects = 0,
    this.declaredLength,
  });

  /// The URL the body came from after redirects. The adapter re-checks it.
  final Uri finalUrl;

  /// How many redirects were followed to reach [finalUrl].
  final int redirects;

  /// The length the response declared (`Content-Length`), if any. Advisory:
  /// a larger value refuses the file early, a smaller one changes nothing.
  final int? declaredLength;

  /// The body. Listened to at most once; cancelled when the adapter stops
  /// reading. The fetcher should deliver it in bounded chunks.
  final Stream<List<int>> body;
}

/// The file does not exist: HTTP 404 or 410, or an absent release asset.
final class FileNotFound extends UnpackedFetchResult {
  const FileNotFound({this.detail = ''});

  /// Technical detail for logs.
  final String detail;
}

/// Why a request failed other than by not found.
enum UnpackedFetchFailure {
  /// No answer in time.
  timeout,

  /// No network connection.
  offline,

  /// An HTTP status other than 2xx, 404 or 410.
  httpStatus,

  /// A redirect broke the package-fetch rules (non-HTTPS, private address,
  /// too many hops).
  redirectRefused,

  /// The body was larger than allowed.
  tooLarge,

  /// Anything else (a broken connection, a fetcher error).
  other,
}

/// The request failed for a reason other than not found.
final class FetchFailed extends UnpackedFetchResult {
  const FetchFailed(this.failure, {this.detail = ''});

  final UnpackedFetchFailure failure;

  /// Technical detail for logs.
  final String detail;
}

/// Fetches the files of an unpacked package. The manifest-link task (5.23)
/// implements it over the package fetcher of design D14; a local
/// implementation serves a picked file (5.25); tests use a fake.
abstract interface class UnpackedFileFetcher {
  /// Requests [url], an HTTPS URL the adapter has already checked. Must
  /// follow redirects only under the package-fetch rules and report the
  /// final URL. May throw; a throw counts as [UnpackedFetchFailure.other].
  Future<UnpackedFetchResult> fetch(Uri url);
}

/// A required file of an unpacked package (the manifest, the bundle or the
/// icon) could not be fetched for a reason other than not found. Nothing
/// is staged.
final class UnpackedFetchException implements Exception {
  const UnpackedFetchException(this.fileName, this.failure, this.detail);

  /// The staged name of the file (`manifest.json`, the bundle or icon name).
  final String fileName;

  final UnpackedFetchFailure failure;

  /// Technical detail for logs.
  final String detail;

  @override
  String toString() =>
      'UnpackedFetchException($fileName, ${failure.name}: $detail)';
}

/// The staging was cancelled. Nothing is staged.
final class UnpackedStagingCancelled implements Exception {
  const UnpackedStagingCancelled();

  @override
  String toString() => 'UnpackedStagingCancelled()';
}

/// Stages unpacked packages into fresh directories under [stagingBase].
final class UnpackedSource {
  UnpackedSource({
    required this.stagingBase,
    required this.fetcher,
    this.onWrite,
  });

  /// Directory in which each staging creates its own fresh directory (as
  /// for [ArchiveReader.stagingBase]). It must exist.
  final Directory stagingBase;

  /// Where the files come from.
  final UnpackedFileFetcher fetcher;

  /// Optional observer of every staged write.
  final StagingWriteObserver? onWrite;

  /// Fetches the manifest at [manifestUrl] and the files it names beside it
  /// and stages them. [manifestUrl] is the link as given (before any
  /// redirect): the files are resolved against it, so a release asset that
  /// redirects to a download host still names its siblings. It must be an
  /// HTTPS URL with a host name, a file path, and no user info or fragment
  /// ([ArgumentError] otherwise; the caller validates the user's link).
  ///
  /// Throws [PackageException] for a package problem,
  /// [UnpackedFetchException] when a required file cannot be fetched and
  /// [UnpackedStagingCancelled] when [cancellation] is cancelled. On every
  /// failure nothing is left under [stagingBase].
  Future<StagedPackage> stage(
    Uri manifestUrl, {
    InstallCancellation? cancellation,
  }) async {
    if (golpoStoreSafe) throw unpackedDisabledException();
    final base = _checkedManifestUrl(manifestUrl);
    final cancel = cancellation ?? InstallCancellation();
    final run = _Run(this, base, cancel);

    // 1. The manifest, in memory (at most 256 KB), and the names it gives.
    final manifestBytes = await run.fetchManifest();
    checkStagedContent(manifestEntryName, manifestBytes, StagedRole.manifest);
    final names = readManifestFileNames(manifestBytes);

    // 2. Every name is checked and resolved before anything else is
    // requested.
    final bundleError = unpackedBundleNameError(names.bundle, base);
    if (bundleError != null) throw PackageException.single(bundleError);
    if (names.icon case final icon? when !isFlatPackageFileName(icon)) {
      throw PackageException.single(_invalidIcon(icon, base));
    }
    checkPackageFileNames(names);
    final bundleUrl = _beside(base, names.bundle);
    final iconUrl = names.icon == null ? null : _beside(base, names.icon!);
    final signatureUrl = _beside(base, signatureEntryName);
    if (bundleUrl == null) {
      throw PackageException.single(
        _bundlePathInvalid(
          names.bundle,
          'does not resolve beside the manifest',
        ),
      );
    }
    if (names.icon != null && iconUrl == null) {
      throw PackageException.single(_invalidIcon(names.icon!, base));
    }
    if (signatureUrl == null) {
      // A manifest URL that passed _checkedManifestUrl always has one.
      throw StateError('no signature URL beside $base');
    }

    // 3. Staging: the manifest, then each file as it streams in.
    run.checkCancelled();
    final staging = await stagingBase.createTemp('golpo-staging-');
    try {
      return await run.stageAll(staging, manifestBytes, [
        (StagedRole.bundle, names.bundle, bundleUrl),
        if (iconUrl != null) (StagedRole.icon, names.icon!, iconUrl),
        (StagedRole.signature, signatureEntryName, signatureUrl),
      ]);
    } catch (_) {
      await removeStagingQuietly(staging);
      rethrow;
    }
  }
}

/// Why [name], the `bundle.file` of a manifest at [manifestUrl], cannot be
/// fetched (`package.bundle-other-host` or `package.bundle-path-invalid`),
/// or null when it is a flat file name ending in `.js` that is not reserved.
PackageError? unpackedBundleNameError(String name, Uri manifestUrl) {
  if (isFlatPackageFileName(name) &&
      name.endsWith('.js') &&
      !isReservedPackageFileName(name)) {
    return null;
  }
  if (_namesAnotherOrigin(name, manifestUrl)) {
    return PackageError(
      PackageErrorCode.packageBundleOtherHost,
      field: 'bundle.file',
      value: _quoted(name),
      detail: 'the bundle must be fetched from beside the manifest',
    );
  }
  return _bundlePathInvalid(
    name,
    'the bundle must be a single file name ending in .js beside the manifest',
  );
}

/// Whether [reference] has an authority (a host) whose origin differs from
/// [base]'s, read the way a WHATWG URL parser (a browser, most HTTP
/// libraries) would resolve it against [base]: tabs and newlines removed,
/// leading and trailing spaces and controls trimmed, backslashes read as
/// slashes, any number of slashes after a special scheme, the user info
/// dropped. A reference whose host cannot be normalised counts as another
/// origin.
bool _namesAnotherOrigin(String reference, Uri base) {
  var s = reference.replaceAll(_tabOrNewline, '');
  s = s.replaceAll(_edgeControls, '').replaceAll(r'\', '/');
  final String scheme;
  String rest;
  final schemeMatch = _schemePrefix.firstMatch(s);
  if (schemeMatch != null) {
    scheme = schemeMatch[1]!.toLowerCase();
    rest = s.substring(schemeMatch.end);
    if (_specialSchemes.contains(scheme)) {
      // `https:name` against an https base is a relative path.
      if (scheme == base.scheme && !rest.startsWith('/')) return false;
      rest = rest.replaceFirst(_leadingSlashes, '');
    } else {
      if (!rest.startsWith('//')) return false; // data:, javascript:, ...
      rest = rest.substring(2);
    }
  } else {
    if (!s.startsWith('//')) return false;
    scheme = base.scheme;
    rest = s.replaceFirst(_leadingSlashes, '');
  }
  var authority = rest.split(_authorityEnd).first;
  final at = authority.lastIndexOf('@');
  if (at >= 0) authority = authority.substring(at + 1);
  if (authority.isEmpty) return false; // `file:///x`: no host at all
  if (scheme != base.scheme) return true;

  String host;
  String? port;
  if (authority.startsWith('[')) return true; // IPv6: never the manifest host
  final colon = authority.lastIndexOf(':');
  if (colon >= 0) {
    host = authority.substring(0, colon);
    port = authority.substring(colon + 1);
  } else {
    host = authority;
  }
  final String decoded;
  try {
    decoded = Uri.decodeComponent(host);
  } on ArgumentError {
    return true;
  } on FormatException {
    return true;
  }
  final normalized = normalizeHostName(decoded.toLowerCase());
  final baseHost = normalizeHostName(base.host);
  if (normalized == null || baseHost == null || normalized != baseHost) {
    return true;
  }
  final effectivePort = port == null || port.isEmpty
      ? _defaultHttpsPort
      : int.tryParse(port);
  final basePort = base.hasPort ? base.port : _defaultHttpsPort;
  return effectivePort != basePort;
}

// not-a-limit: the default HTTPS port (RFC 9110)
const _defaultHttpsPort = 443;

final _tabOrNewline = RegExp('[\t\n\r]');
final _edgeControls = RegExp(r'^[\x00-\x20]+|[\x00-\x20]+$');
final _schemePrefix = RegExp(r'^([A-Za-z][A-Za-z0-9+.-]*):');
final _leadingSlashes = RegExp('^/+');
final _authorityEnd = RegExp('[/?#]');

/// Schemes a WHATWG URL parser reads with an authority after any number of
/// slashes.
/// (`file` is special too, but its host follows exactly two slashes, so it
/// is read like the other schemes.)
const _specialSchemes = {'http', 'https', 'ws', 'wss', 'ftp'};

/// [url] if it can serve as the base of an unpacked package.
Uri _checkedManifestUrl(Uri url) {
  final host = url.host;
  if (url.scheme != 'https' ||
      host.isEmpty ||
      normalizeHostName(host) == null ||
      url.userInfo.isNotEmpty ||
      url.hasFragment ||
      url.pathSegments.isEmpty ||
      url.pathSegments.last.isEmpty ||
      url.toString().length > fetchMaxUrlLength) {
    throw ArgumentError.value(
      _quoted(url.toString()),
      'manifestUrl',
      'must be an https URL of a file with a host name and no user info or '
          'fragment',
    );
  }
  return url;
}

/// The URL of [name] beside the manifest at [base], or null when
/// resolution does not land exactly in the manifest's directory (checked
/// independently of how [Uri.resolve] got there).
Uri? _beside(Uri base, String name) {
  if (!isFlatPackageFileName(name) && name != signatureEntryName) return null;
  final resolved = base.resolve(name);
  final dir = base.path.substring(0, base.path.lastIndexOf('/') + 1);
  final sameOrigin =
      resolved.scheme == 'https' &&
      resolved.host == base.host &&
      resolved.port == base.port &&
      resolved.userInfo.isEmpty;
  if (!sameOrigin ||
      resolved.hasQuery ||
      resolved.hasFragment ||
      resolved.path != '$dir$name' ||
      resolved.pathSegments.isEmpty ||
      resolved.pathSegments.last != name) {
    return null;
  }
  return resolved;
}

PackageError _bundlePathInvalid(String name, String why) => PackageError(
  PackageErrorCode.packageBundlePathInvalid,
  field: 'bundle.file',
  value: _quoted(name),
  detail: why,
);

PackageError _invalidIcon(String name, Uri base) => PackageError(
  PackageErrorCode.manifestInvalidField,
  field: 'icon.file',
  value: _quoted(name),
  detail: _namesAnotherOrigin(name, base)
      ? 'the icon must be fetched from beside the manifest'
      : 'the icon must be a single file name ending in .png or .svg beside '
            'the manifest',
);

/// [text] made printable and bounded for an error value.
String _quoted(String text) {
  final printable = printablePackageName(text);
  return printable.length <= maxEntryNameBytes
      ? printable
      : '${printable.substring(0, maxEntryNameBytes)}…';
}

/// One staging: the fetches, the shared budget and cancellation.
final class _Run {
  _Run(this.source, this.base, this.cancel);

  final UnpackedSource source;
  final Uri base;
  final InstallCancellation cancel;

  void checkCancelled() {
    if (cancel.isCancelled) throw const UnpackedStagingCancelled();
  }

  Future<Uint8List> fetchManifest() async {
    final result = await _fetch(base);
    switch (result) {
      case FileNotFound(:final detail):
        throw PackageException.single(
          PackageError(
            PackageErrorCode.packageUnreadable,
            field: manifestEntryName,
            detail: 'there is no manifest.json at the link ($detail)',
          ),
        );
      case FetchFailed(failure: UnpackedFetchFailure.tooLarge):
        throw PackageException.single(
          _tooLarge(manifestEntryName, maxManifestBytes + 1, maxManifestBytes),
        );
      case FetchFailed(:final failure, :final detail):
        throw UnpackedFetchException(manifestEntryName, failure, detail);
      case final FetchedFile file:
        final out = BytesBuilder(copy: false);
        try {
          await _drain(file, maxManifestBytes, (chunk) async => out.add(chunk));
        } on _OverLimit catch (e) {
          throw PackageException.single(
            _tooLarge(manifestEntryName, e.size, maxManifestBytes),
          );
        } on _BodyFailed catch (e) {
          throw UnpackedFetchException(
            manifestEntryName,
            UnpackedFetchFailure.other,
            e.detail,
          );
        }
        return out.takeBytes();
    }
  }

  Future<StagedPackage> stageAll(
    Directory staging,
    Uint8List manifestBytes,
    List<(StagedRole, String, Uri)> planned,
  ) async {
    final stagingReal = await staging.resolveSymbolicLinks();
    final files = <StagedFile>[];

    final manifestFile = await createStagedFile(stagingReal, manifestEntryName);
    final manifestSink = await manifestFile.open(mode: FileMode.writeOnly);
    try {
      await manifestSink.writeFrom(manifestBytes);
      source.onWrite?.call(manifestEntryName, manifestBytes.length);
    } finally {
      await manifestSink.close();
    }
    var total = manifestBytes.length;
    files.add(
      StagedFile(
        role: StagedRole.manifest,
        name: manifestEntryName,
        path: manifestFile.path,
        size: manifestBytes.length,
        sha256: hexOf(const DartSha256().hashSync(manifestBytes).bytes),
      ),
    );

    for (final (role, name, url) in planned) {
      final staged = await _stageOne(stagingReal, role, name, url, total);
      if (staged == null) continue; // an unsigned package
      total += staged.size;
      files.add(staged);
    }

    await auditStagingDirectory(stagingReal, files);
    return StagedPackage(
      directory: Directory(stagingReal),
      files: files,
      manifestBytes: manifestBytes,
    );
  }

  /// Fetches and stages one file; null for a signature that is not found.
  Future<StagedFile?> _stageOne(
    String stagingReal,
    StagedRole role,
    String name,
    Uri url,
    int total,
  ) async {
    final remaining = maxPackageBytes - total;
    final limit = switch (role) {
      StagedRole.icon => remaining < maxIconBytes ? remaining : maxIconBytes,
      StagedRole.signature =>
        remaining < maxSignatureBytes ? remaining : maxSignatureBytes,
      _ => remaining,
    };
    final signature = role == StagedRole.signature;
    final result = await _fetch(url);
    final FetchedFile file;
    switch (result) {
      case FileNotFound():
        if (signature) return null;
        throw PackageException.single(_notFound(role, name));
      case FetchFailed(:final failure, :final detail):
        if (signature) throw _signatureUnavailable('${failure.name}: $detail');
        if (failure == UnpackedFetchFailure.tooLarge) {
          throw PackageException.single(_tooLarge(name, limit + 1, limit));
        }
        throw UnpackedFetchException(name, failure, detail);
      case final FetchedFile fetched:
        file = fetched;
    }

    final staged = await createStagedFile(stagingReal, name);
    final sink = await staged.open(mode: FileMode.writeOnly);
    final hash = const DartSha256().newHashSink();
    final head = BytesBuilder(copy: true);
    var written = 0;
    try {
      await _drain(file, limit, (chunk) async {
        hash.add(chunk);
        if (head.length < archiveHeadBytes) {
          final take = archiveHeadBytes - head.length;
          head.add(
            chunk.length <= take
                ? chunk
                : Uint8List.sublistView(chunk, 0, take),
          );
        }
        await sink.writeFrom(chunk);
        written += chunk.length;
        source.onWrite?.call(name, chunk.length);
      });
    } on _OverLimit catch (e) {
      // A signature over its own limit is an oversized response (spec,
      // "Signature fetch errors fail the install"); one that only overflows
      // the shared budget fails like any file of a package over 5 MB
      // ("Unpacked form size limits"). Either way the install fails and
      // nothing is downgraded to unsigned.
      if (signature && limit == maxSignatureBytes) {
        throw _signatureUnavailable(
          'the signature is larger than $limit bytes',
        );
      }
      throw PackageException.single(_tooLarge(name, e.size, limit));
    } on _BodyFailed catch (e) {
      if (signature) throw _signatureUnavailable(e.detail);
      throw UnpackedFetchException(name, UnpackedFetchFailure.other, e.detail);
    } finally {
      await sink.close();
    }
    checkStagedContent(name, head.takeBytes(), role);
    hash.close();
    return StagedFile(
      role: role,
      name: name,
      path: staged.path,
      size: written,
      sha256: hexOf(hash.hashSync().bytes),
    );
  }

  /// Requests [url], honouring cancellation while the request is pending,
  /// and re-checks where a body came from.
  Future<UnpackedFetchResult> _fetch(Uri url) async {
    checkCancelled();
    final pending =
        Future<UnpackedFetchResult>.sync(() => source.fetcher.fetch(url))
            .then<UnpackedFetchResult>(
              (r) => r,
              onError: (Object e) => FetchFailed(
                UnpackedFetchFailure.other,
                detail: 'the fetcher failed (${e.runtimeType})',
              ),
            );
    final result = await Future.any<UnpackedFetchResult?>([
      pending,
      cancel.whenCancelled.then((_) => null),
    ]);
    if (result == null || cancel.isCancelled) {
      // Whatever arrives later is never read.
      unawaited(pending.then(_discard));
      throw const UnpackedStagingCancelled();
    }
    if (result is FetchedFile && !_acceptableFinalUrl(result)) {
      await _discard(result);
      return FetchFailed(
        UnpackedFetchFailure.redirectRefused,
        detail:
            'the response came from a refused address after '
            '${result.redirects} redirects',
      );
    }
    return result;
  }

  /// Reads [file]'s body chunk by chunk into [consume], stopping before the
  /// first chunk that would take it past [limit] bytes.
  Future<void> _drain(
    FetchedFile file,
    int limit,
    Future<void> Function(Uint8List chunk) consume,
  ) async {
    final declared = file.declaredLength;
    if (declared != null && declared > limit) {
      await _discard(file);
      throw _OverLimit(declared);
    }
    final body = StreamIterator(file.body);
    // Cancelling the iterator completes a pending moveNext with false, so a
    // body that stalls or drips cannot hold a cancelled staging open.
    unawaited(cancel.whenCancelled.then((_) => body.cancel()));
    var received = 0;
    try {
      while (true) {
        final bool more;
        try {
          more = await body.moveNext();
        } on Object catch (e) {
          checkCancelled();
          throw _BodyFailed('the response broke off (${e.runtimeType})');
        }
        checkCancelled();
        if (!more) return;
        // Copied, so the producer changing its buffer cannot alter what was
        // checked, hashed and written.
        final chunk = Uint8List.fromList(body.current);
        if (received + chunk.length > limit) {
          throw _OverLimit(received + chunk.length);
        }
        received += chunk.length;
        await consume(chunk);
      }
    } finally {
      await _cancelQuietly(body);
    }
  }
}

bool _acceptableFinalUrl(FetchedFile file) {
  final url = file.finalUrl;
  return url.scheme == 'https' &&
      url.host.isNotEmpty &&
      url.userInfo.isEmpty &&
      file.redirects >= 0 &&
      file.redirects <= fetchMaxRedirects;
}

Future<void> _discard(UnpackedFetchResult result) async {
  if (result is! FetchedFile) return;
  try {
    await result.body.listen(null).cancel();
  } on Object {
    // Already listened to or failing: nothing more to release.
  }
}

Future<void> _cancelQuietly(StreamIterator<List<int>> body) async {
  try {
    await body.cancel();
  } on Object {
    // The body's own cancel failed; the staging error stands.
  }
}

PackageError _tooLarge(String name, int size, int limit) => PackageError(
  PackageErrorCode.packageTooLarge,
  field: name,
  detail: '$name has at least $size bytes, limit is $limit; reading stopped',
);

PackageError _notFound(StagedRole role, String name) => switch (role) {
  StagedRole.bundle => PackageError(
    PackageErrorCode.packageBundleMissing,
    field: name,
    detail: 'the bundle named by the manifest is not beside it',
  ),
  _ => PackageError(
    PackageErrorCode.manifestInvalidField,
    field: 'icon.file',
    value: name,
    detail: 'the icon named by the manifest is not beside it',
  ),
};

PackageException _signatureUnavailable(String detail) =>
    PackageException.single(
      PackageError(
        PackageErrorCode.packageSignatureUnavailable,
        field: signatureEntryName,
        detail: detail,
      ),
    );

final class _OverLimit implements Exception {
  const _OverLimit(this.size);

  final int size;
}

final class _BodyFailed implements Exception {
  const _BodyFailed(this.detail);

  final String detail;
}
