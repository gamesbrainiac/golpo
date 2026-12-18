/// Manifest-link installs (task 5.23 of add-plugin-runtime; design D14,
/// D15; plugin-management spec, "Install from a manifest link or manifest
/// file", "Package downloads follow secure redirects").
///
/// A manifest link is an HTTPS link to a `manifest.json` with the bundle it
/// names (and an optional icon and `signature`) beside it. [ManifestLinkSource]
/// is the install source for it: the installer asks it to stage the files
/// ([StagingInstallSource.stage]) instead of reading an archive, and from
/// staging on everything (verification, hash, signature, API version,
/// trust, pin, consent, commit) is the archive's one code path.
///
/// * The files are staged by the unpacked-source adapter ([UnpackedSource],
///   task 1.14), which checks the bundle name (a bundle on another host is
///   `package.bundle-other-host` before anything is requested from it),
///   resolves every file against the link as given (the manifest's own
///   directory on the manifest's host) and refuses a missing bundle with
///   `package.bundle-missing`.
/// * Every request goes through the [PackageFetcher] of design D14
///   ([PackageLinkFileFetcher]): HTTPS and private-address checks at every
///   hop, at most five redirects, no loops.
/// * One budget, [maxPackageBytes], covers the manifest, bundle, icon and
///   signature together. The adapter enforces it chunk by chunk, and each
///   request is also sent with only what is left of it as its body limit
///   (the manifest at most [maxManifestBytes]), so the client stops reading
///   as soon as a body would pass it and nothing past the budget is ever
///   buffered.
/// * A required file that cannot be downloaded is refused with the fetcher's
///   own failure (a [PackageFetchException], so the installer reports
///   [PackageDownloadRefused], or `package.too-large` past the budget).
///   Error details name at most a host and a status, never a path or query
///   string.
/// * The `signature` (and the icon) are requested beside the manifest under
///   the same rules (task 1.19). Only 404, 410 or, for a repository release,
///   a name the release does not list means there is none; for the
///   signature every other outcome is `package.signature-unavailable`
///   before anything is kept (see [UnpackedSource]).
///
/// The update source is the link itself: kind [InstallSourceKind.url] with
/// the link without userinfo, query string or fragment (design D15:
/// "The update source is stored as the manifest URL").
library;

import 'dart:async';
import 'dart:io';

import '../policy.dart';
import '../services/secure_http_client.dart' show SecureHttpFailure;
import 'archive_reader.dart';
import 'install_source.dart';
import 'installer.dart' show InstallCancellation;
import 'package_fetch.dart';
import 'unpacked_source.dart';

/// An install source that stages its own files instead of producing an
/// archive stream (the unpacked form). The installer calls [stage] in place
/// of reading [open].
abstract interface class StagingInstallSource implements InstallSource {
  /// Stages the package into a fresh directory under [stagingBase] (which
  /// exists) and returns it. Throws a [PackageException] for a package
  /// problem, a [PackageFetchException] for a download refusal and
  /// [UnpackedStagingCancelled] when [cancellation] is cancelled; on every
  /// failure nothing is left under [stagingBase].
  Future<StagedPackage> stage(
    Directory stagingBase,
    InstallCancellation cancellation,
  );
}

/// An HTTPS link to a `manifest.json` (kind [InstallSourceKind.url]).
final class ManifestLinkSource implements StagingInstallSource {
  ManifestLinkSource(
    this.url, {
    required this._fetcher,
    this._releaseAssetNames,
  }) : origin = boundedOrigin(displayPackageUrl(url));

  /// The link as given; never logged or shown whole (see [origin]).
  final String url;

  final PackageFetcher _fetcher;

  /// For a repository release, the names of all of its assets: a release
  /// that does not list `signature` has none, and it is not requested (see
  /// [PackageLinkFileFetcher.releaseAssetNames]). Null for a plain link.
  final Set<String>? _releaseAssetNames;

  @override
  InstallSourceKind get kind => InstallSourceKind.url;

  /// The link without userinfo, query string or fragment.
  @override
  final String origin;

  /// A manifest link has no archive; the installer uses [stage].
  @override
  Stream<List<int>> open() => Stream.error(
    UnsupportedError('a manifest link is staged, not read as an archive'),
  );

  @override
  Future<StagedPackage> stage(
    Directory stagingBase,
    InstallCancellation cancellation,
  ) async {
    // Task 5.27: a store build makes no manifest request (compiled out).
    if (golpoStoreSafe) throw unpackedDisabledException();
    final link = manifestLinkUri(url);
    final files = PackageLinkFileFetcher(
      _fetcher,
      releaseAssetNames: _releaseAssetNames,
    );
    try {
      return await UnpackedSource(
        stagingBase: stagingBase,
        fetcher: files,
      ).stage(link, cancellation: cancellation);
    } on UnpackedFetchException catch (e) {
      throw files.lastRefusal ??
          PackageFetchException(_asDownloadFailure(e.failure), e.failure.name);
    }
  }
}

/// [url] as a manifest link the adapter accepts: HTTPS, a host name, no
/// userinfo, a file path; the fragment is dropped (it is never sent).
/// Throws a [PackageFetchException] otherwise, naming nothing of the link.
Uri manifestLinkUri(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null) {
    throw PackageFetchException(PackageFetchFailure.invalidLink, 'bad URL');
  }
  if (uri.scheme.toLowerCase() != 'https') {
    throw PackageFetchException(PackageFetchFailure.insecure);
  }
  final link = uri.removeFragment();
  if (link.host.isEmpty ||
      link.userInfo.isNotEmpty ||
      link.pathSegments.isEmpty ||
      link.pathSegments.last.isEmpty ||
      link.toString().length > fetchMaxUrlLength) {
    throw PackageFetchException(
      PackageFetchFailure.invalidLink,
      'not a file link',
    );
  }
  return link;
}

/// The unpacked adapter's files, fetched through a [PackageFetcher] under
/// one shared budget of [maxPackageBytes] (see the library comment). One
/// instance serves one staging.
final class PackageLinkFileFetcher implements UnpackedFileFetcher {
  PackageLinkFileFetcher(this._fetcher, {Set<String>? releaseAssetNames})
    : releaseAssetNames = releaseAssetNames == null
          ? null
          : Set.unmodifiable(releaseAssetNames);

  final PackageFetcher _fetcher;

  /// For a repository release, the names of every asset it lists, or null
  /// for a plain link. A release that does not list `signature` has none:
  /// that request is answered [FileNotFound] without being made, which means
  /// unsigned (an absent release asset, design D9, task 1.19). Every other
  /// file, and a listed signature, is requested beside the manifest (never
  /// at the URL the release document gives for it), where only 404 or 410
  /// means absent.
  final Set<String>? releaseAssetNames;
  var _received = 0;
  var _requests = 0;

  /// Body bytes received so far, over every file.
  int get received => _received;

  /// The last download refusal seen, at request time or while a body was
  /// read; null if none.
  PackageFetchException? get lastRefusal => _lastRefusal;
  PackageFetchException? _lastRefusal;

  @override
  Future<UnpackedFetchResult> fetch(Uri url) async {
    // Task 5.27: a store build requests no file (compiled out).
    if (golpoStoreSafe) {
      return const FetchFailed(
        UnpackedFetchFailure.other,
        detail: 'not available in App Store-safe mode',
      );
    }
    final remaining = maxPackageBytes - _received;
    // The first request is the manifest, which has its own smaller limit.
    final limit = _requests++ == 0 && remaining > maxManifestBytes
        ? maxManifestBytes
        : remaining;
    final assets = releaseAssetNames;
    if (assets != null &&
        !assets.contains(signatureEntryName) &&
        url.pathSegments.isNotEmpty &&
        url.pathSegments.last == signatureEntryName) {
      return const FileNotFound(detail: 'the release has no signature asset');
    }
    final PackageDownload download;
    try {
      download = await _fetcher.download(url.toString(), maxBytes: limit);
    } on PackageFetchException catch (e) {
      if (e.failure == PackageFetchFailure.notFound) {
        return FileNotFound(detail: e.detail ?? '');
      }
      _lastRefusal = e;
      return FetchFailed(_unpackedFailure(e), detail: e.detail ?? '');
    }
    return FetchedFile(
      finalUrl: download.finalUrl,
      redirects: download.redirects,
      body: download.body.transform(
        StreamTransformer.fromHandlers(
          handleData: (chunk, sink) {
            _received += chunk.length;
            sink.add(chunk);
          },
          handleError: (error, stack, sink) {
            if (error is PackageFetchException) _lastRefusal = error;
            sink.addError(error, stack);
          },
        ),
      ),
    );
  }
}

/// The adapter's reason for a refused request. An unavailable host keeps
/// whether it was a timeout or no network (the client's reason token), so the
/// log of a `package.signature-unavailable` says which.
UnpackedFetchFailure _unpackedFailure(PackageFetchException e) =>
    switch (e.failure) {
      PackageFetchFailure.tooLarge => UnpackedFetchFailure.tooLarge,
      PackageFetchFailure.insecure ||
      PackageFetchFailure.redirectNotFollowed ||
      PackageFetchFailure.privateAddress ||
      PackageFetchFailure.invalidLink => UnpackedFetchFailure.redirectRefused,
      PackageFetchFailure.notFound ||
      PackageFetchFailure.unavailable => _unavailableReason(e.detail),
    };

UnpackedFetchFailure _unavailableReason(String? detail) {
  if (detail == SecureHttpFailure.timeout.reason) {
    return UnpackedFetchFailure.timeout;
  }
  if (detail == SecureHttpFailure.dnsFailed.reason ||
      detail == SecureHttpFailure.connectFailed.reason) {
    return UnpackedFetchFailure.offline;
  }
  return UnpackedFetchFailure.httpStatus;
}

PackageFetchFailure _asDownloadFailure(UnpackedFetchFailure failure) =>
    switch (failure) {
      UnpackedFetchFailure.redirectRefused =>
        PackageFetchFailure.redirectNotFollowed,
      UnpackedFetchFailure.tooLarge => PackageFetchFailure.tooLarge,
      UnpackedFetchFailure.timeout ||
      UnpackedFetchFailure.offline ||
      UnpackedFetchFailure.httpStatus ||
      UnpackedFetchFailure.other => PackageFetchFailure.unavailable,
    };
