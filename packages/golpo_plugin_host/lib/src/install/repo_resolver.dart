/// The GitHub repository resolver (task 5.16 of add-plugin-runtime; design
/// D14; plugin-management spec, "Install from a repository address").
///
/// A repository address `https://github.com/<owner>/<repo>` is turned into
/// the package of the repository's latest published release, which is then
/// installed like a package link ([RepositoryPackageSource] reads the asset
/// through the [PackageFetcher], so the asset download gets the redirect,
/// address and size rules of D14).
///
/// * [RepositoryAddress.tryParse] recognises addresses strictly: exactly the
///   host `github.com`, `https`, no userinfo, port, query or fragment, and
///   exactly two path segments. Look-alike hosts and path tricks are not
///   repository addresses.
/// * [RepositoryResolver.latestRelease] asks the public API for
///   `/repos/<owner>/<repo>/releases/latest` (which excludes drafts and
///   pre-releases) through the [SecureHttpClient], with no token, no cookie
///   and a bounded response, and keeps the `.golpo` assets. One asset
///   installs directly; several are returned for the user to choose from.
///   Asset precedence (task 5.24, design D15): a release with a `.golpo`
///   asset is a package release and its `manifest.json` is ignored; a
///   release with no `.golpo` asset but a `manifest.json` asset is an
///   unpacked release ([RepositoryRelease.unpacked]): its only asset is the
///   manifest, which installs through the manifest-link path
///   ([RepositoryManifestSource]) with the bundle read from beside it, so a
///   release that lacks the bundle is refused with the plain "plugin file
///   not found" message. Either way the repository address is the update
///   source.
/// * Offline, the service limiting requests (403, 429), a server error or an
///   unreadable answer all map to [RepositoryLookupFailure.unavailable]
///   (Retry is offered); no release, or no `.golpo` asset in it, to
///   [RepositoryLookupFailure.noPackage].
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/net_io.dart';

import '../policy.dart';
import '../services/secure_http_client.dart';
import 'archive_reader.dart' show StagedPackage, unpackedDisabledException;
import 'install_outcome.dart';
import 'install_source.dart';
import 'installer.dart' show InstallCancellation;
import 'manifest_link.dart';
import 'package_fetch.dart';
import 'update_check_store.dart' show usableValidator;

/// Shown when the repository has no release or no package in it (spec text).
const String noPackageInRepositoryMessage =
    "No Golpo plugin was found in this repository's latest release";

/// Shown when the lookup failed offline or because requests are limited.
const String repositoryUnavailableMessage =
    'This repository could not be checked right now. Check your connection '
    'and try again.';

/// Tells the user which links Golpo accepts (spec, "Address that is not a
/// repository").
const String acceptedLinksMessage =
    'Golpo accepts a link to a plugin package (a .golpo file) or the address '
    'of a GitHub repository, such as https://github.com/owner/repository, '
    'whose latest release has one.';

/// [acceptedLinksMessage] when [outcome] shows that a link was neither a
/// repository address nor a package (what it led to is not an archive), else
/// null.
String? linkKindsExplanation(InstallOutcome outcome) {
  if (outcome is! PackageInvalid) return null;
  final unreadable = outcome.errors.any(
    (e) => e.code.code == 'package.unreadable',
  );
  return unreadable ? acceptedLinksMessage : null;
}

/// A recognised GitHub repository address.
final class RepositoryAddress {
  const RepositoryAddress._(this.owner, this.repo);

  final String owner;
  final String repo;

  /// `owner/repo`, as shown on the consent screen.
  String get name => '$owner/$repo';

  /// The canonical address, stored as the plugin's update source.
  String get url => 'https://github.com/$owner/$repo';

  /// The address in [text], or null when [text] is not exactly a repository
  /// address (a trailing slash and a `.git` suffix are accepted).
  static RepositoryAddress? tryParse(String text) {
    final trimmed = text.trim();
    // Anything that could hide a different path once decoded is refused.
    if (trimmed.contains('%') || trimmed.contains(r'\')) return null;
    // `Uri` resolves dot segments, which would hide where the path leads.
    if (trimmed.split('/').skip(3).any((s) => s == '.' || s == '..')) {
      return null;
    }
    final Uri uri;
    try {
      uri = Uri.parse(trimmed);
    } on FormatException {
      return null;
    }
    if (uri.scheme != 'https' ||
        uri.host != _githubHost ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort ||
        uri.hasQuery ||
        uri.hasFragment) {
      return null;
    }
    var segments = uri.pathSegments;
    if (segments.length == 3 && segments.last.isEmpty) {
      segments = segments.sublist(0, 2);
    }
    if (segments.length != 2) return null;
    final owner = segments[0];
    var repo = segments[1];
    if (repo.endsWith('.git')) repo = repo.substring(0, repo.length - 4);
    if (!_ownerPattern.hasMatch(owner) ||
        !_repoPattern.hasMatch(repo) ||
        repo == '.' ||
        repo == '..') {
      return null;
    }
    return RepositoryAddress._(owner, repo);
  }

  @override
  String toString() => 'RepositoryAddress($name)';
}

const String _githubHost = 'github.com';
const String _githubApiHost = 'api.github.com';
final RegExp _ownerPattern = RegExp(r'^[A-Za-z0-9](?:[A-Za-z0-9-]*)$');
final RegExp _repoPattern = RegExp(r'^[A-Za-z0-9._-]+$');
const String _packageSuffix = '.golpo';
const String _manifestAssetName = 'manifest.json';

/// One `.golpo` file of a release.
final class ReleaseAsset {
  const ReleaseAsset({required this.name, required this.url});

  /// The file name, bounded for display.
  final String name;

  /// The download link (HTTPS; read through the [PackageFetcher]).
  final String url;
}

/// The latest release of a repository and its `.golpo` assets (at least
/// one), or, when it has none, its `manifest.json` asset ([unpacked]).
final class RepositoryRelease {
  RepositoryRelease({
    required this.address,
    required this.tag,
    required List<ReleaseAsset> assets,
    this.unpacked = false,
    Set<String>? assetNames,
  }) : assets = List.unmodifiable(assets),
       assetNames = assetNames == null ? null : Set.unmodifiable(assetNames);

  /// For an [unpacked] release read from the release document, the names of
  /// every asset it lists (task 1.19): when `signature` is not among them
  /// the release has no signature, it is not requested, and the package is
  /// unsigned. Null when unknown (a release built by hand), in which case
  /// the signature is requested and only 404 or 410 means absent.
  final Set<String>? assetNames;

  /// Whether the release has no `.golpo` asset and is installed from its
  /// `manifest.json` and the bundle beside it; [assets] is then that one
  /// manifest asset.
  final bool unpacked;

  final RepositoryAddress address;

  /// The release tag as published.
  final String tag;

  /// The tag without a leading `v`, shown as the release version.
  String get version => tag.startsWith(RegExp('[vV]')) ? tag.substring(1) : tag;

  /// The `.golpo` assets in release order (the manifest asset alone for an
  /// [unpacked] release).
  final List<ReleaseAsset> assets;

  /// The asset to install without asking, or null when the user must
  /// choose.
  ReleaseAsset? get onlyAsset => assets.length == 1 ? assets.single : null;

  /// The install source for [asset], one of [assets].
  InstallSource source(ReleaseAsset asset, PackageFetcher fetcher) => unpacked
      ? RepositoryManifestSource._(this, asset, fetcher)
      : RepositoryPackageSource._(this, asset, fetcher);
}

/// Why a repository lookup gave no package.
enum RepositoryLookupFailure {
  /// No release, or no `.golpo` asset in the latest one.
  noPackage(noPackageInRepositoryMessage, canRetry: false),

  /// Offline, requests limited or the service failed: try again later.
  unavailable(repositoryUnavailableMessage, canRetry: true);

  const RepositoryLookupFailure(this.userMessage, {required this.canRetry});

  /// Plain words for the user.
  final String userMessage;

  /// Whether the user is offered Retry.
  final bool canRetry;
}

/// A repository lookup that gave no package.
final class RepositoryLookupException implements Exception {
  RepositoryLookupException(this.failure, [this.detail]);

  final RepositoryLookupFailure failure;

  /// Host-side diagnostic: a status or reason token only.
  final String? detail;

  String get userMessage => failure.userMessage;

  @override
  String toString() =>
      'RepositoryLookupException(${failure.name}'
      '${detail == null ? '' : ': $detail'})';
}

/// The answer of a conditional lookup ([RepositoryResolver.latestReleaseIfChanged]).
final class ReleaseLookup {
  const ReleaseLookup({this.release, this.etag});

  /// The latest release, or null when the service answered `304 Not
  /// Modified` (the release is the one the request's `ETag` named).
  final RepositoryRelease? release;

  /// The `ETag` of the answer, or null when it had none (or an unusable
  /// one).
  final String? etag;

  /// Whether nothing changed since the request's `ETag`.
  bool get notModified => release == null;
}

/// Looks up the latest release of a repository. Holds no state.
final class RepositoryResolver {
  /// [apiHostForTesting] and [trustedRootsForTesting] exist for tests with a
  /// local server only; production code never passes them.
  RepositoryResolver({
    this._resolver = const SystemHostResolver(),
    this._connector = const SystemPinnedConnector(),
    this._timeouts = const SecureHttpTimeouts(),
    String apiHostForTesting = _githubApiHost,
    SecurityContext? trustedRootsForTesting,
  }) : _apiHost = apiHostForTesting,
       _roots = trustedRootsForTesting;

  final HostResolver _resolver;
  final PinnedConnector _connector;
  final SecureHttpTimeouts _timeouts;
  final String _apiHost;
  final SecurityContext? _roots;

  /// The latest published release of [address] with its `.golpo` assets.
  /// Fails with a [RepositoryLookupException] only.
  Future<RepositoryRelease> latestRelease(RepositoryAddress address) async =>
      (await latestReleaseIfChanged(address)).release!;

  /// Like [latestRelease], but sends [etag] (the `ETag` of an earlier
  /// answer) as `If-None-Match`; a `304` gives a lookup with no release
  /// ([ReleaseLookup.notModified]). Without [etag] the answer always has a
  /// release. Fails with a [RepositoryLookupException] only.
  Future<ReleaseLookup> latestReleaseIfChanged(
    RepositoryAddress address, {
    String? etag,
  }) async {
    // Task 5.20: a store build makes no repository request (compiled out).
    if (golpoStoreSafe) {
      throw RepositoryLookupException(
        RepositoryLookupFailure.unavailable,
        'repository lookups are not available in App Store-safe mode',
      );
    }
    final client = SecureHttpClient(
      allowlist: DomainAllowlist.parse([_apiHost]),
      resolver: _resolver,
      connector: _connector,
      timeouts: _timeouts,
      trustedRootsForTesting: _roots,
    );
    final String text;
    String? answerEtag;
    try {
      final response = await client.send(
        SecureHttpRequest(
          'https://$_apiHost/repos/${address.owner}/${address.repo}'
          '/releases/latest',
          headers: {
            'accept': 'application/vnd.github+json',
            'user-agent': 'Golpo',
            'if-none-match': ?usableValidator(etag),
          },
          maxResponseBytes: releaseDocumentMaxBytes,
          followRedirects: false,
        ),
      );
      final status = response.statusCode;
      // not-a-limit: HTTP status Not Modified
      if (status == 304 && etag != null) {
        response.abort();
        return const ReleaseLookup();
      }
      // not-a-limit: HTTP status OK
      if (status != 200) {
        response.abort();
        throw RepositoryLookupException(
          // not-a-limit: HTTP status Not Found
          status == 404
              ? RepositoryLookupFailure.noPackage
              : RepositoryLookupFailure.unavailable,
          'the API answered $status',
        );
      }
      answerEtag = usableValidator(response.headers['etag']?.firstOrNull);
      text = utf8.decode(await response.readBytes());
    } on SecureHttpException catch (e) {
      throw RepositoryLookupException(
        RepositoryLookupFailure.unavailable,
        e.failure.reason,
      );
    } on FormatException {
      throw RepositoryLookupException(
        RepositoryLookupFailure.unavailable,
        'unreadable answer',
      );
    }
    return ReleaseLookup(
      release: _readRelease(address, text),
      etag: answerEtag,
    );
  }
}

RepositoryRelease _readRelease(RepositoryAddress address, String text) {
  final Object? document;
  try {
    document = jsonDecode(text);
  } on FormatException {
    throw RepositoryLookupException(
      RepositoryLookupFailure.unavailable,
      'unreadable answer',
    );
  }
  if (document is! Map<String, Object?>) {
    throw RepositoryLookupException(
      RepositoryLookupFailure.unavailable,
      'unexpected answer',
    );
  }
  final tag = document['tag_name'];
  if (tag is! String || tag.trim().isEmpty) {
    throw RepositoryLookupException(
      RepositoryLookupFailure.unavailable,
      'no release tag',
    );
  }
  // The API already leaves these out; a mistaken answer is not trusted.
  if (document['draft'] == true || document['prerelease'] == true) {
    throw RepositoryLookupException(
      RepositoryLookupFailure.noPackage,
      'not a published release',
    );
  }
  final listed = document['assets'];
  final assets = <ReleaseAsset>[];
  final names = <String>{};
  ReleaseAsset? manifest;
  if (listed is List<Object?>) {
    for (final entry in listed) {
      if (entry is! Map<String, Object?>) continue;
      final name = entry['name'];
      final url = entry['browser_download_url'];
      if (name is! String || url is! String) continue;
      names.add(name);
      final isPackage = name.toLowerCase().endsWith(_packageSuffix);
      if (!isPackage && name != _manifestAssetName) continue;
      if (Uri.tryParse(url)?.scheme.toLowerCase() != 'https') continue;
      final asset = ReleaseAsset(
        name: boundedDisplayText(name, maxInstallOriginChars),
        url: url,
      );
      if (isPackage) {
        assets.add(asset);
      } else {
        manifest ??= asset;
      }
    }
  }
  // Precedence: a `.golpo` asset first, then the manifest and its bundle.
  if (assets.isEmpty && manifest != null) {
    return RepositoryRelease(
      address: address,
      tag: boundedDisplayText(tag.trim(), maxInstallOriginChars),
      assets: [manifest],
      unpacked: true,
      assetNames: names,
    );
  }
  if (assets.isEmpty) {
    throw RepositoryLookupException(
      RepositoryLookupFailure.noPackage,
      'no .golpo asset',
    );
  }
  return RepositoryRelease(
    address: address,
    tag: boundedDisplayText(tag.trim(), maxInstallOriginChars),
    assets: assets,
  );
}

/// One asset of a repository's latest release (kind
/// [InstallSourceKind.repo]). The origin is the repository address, which is
/// stored as the update source.
final class RepositoryPackageSource implements InstallSource {
  RepositoryPackageSource._(this.release, this.asset, this._fetcher)
    : origin = boundedOrigin(release.address.url);

  final RepositoryRelease release;
  final ReleaseAsset asset;
  final PackageFetcher _fetcher;

  @override
  InstallSourceKind get kind => InstallSourceKind.repo;

  @override
  final String origin;

  @override
  Stream<List<int>> open() => _fetcher.open(asset.url);
}

/// The manifest asset of a repository's latest release with no `.golpo`
/// asset (kind [InstallSourceKind.repo], task 5.24). The installer stages
/// the files through the manifest-link path: the manifest asset and the
/// bundle (with the optional icon and `signature`) beside it, under the
/// same redirect, address and size rules. The origin is the repository
/// address, which is stored as the update source.
final class RepositoryManifestSource implements StagingInstallSource {
  RepositoryManifestSource._(this.release, this.asset, PackageFetcher fetcher)
    : origin = boundedOrigin(release.address.url),
      _link = ManifestLinkSource(
        asset.url,
        fetcher: fetcher,
        releaseAssetNames: release.assetNames,
      );

  final RepositoryRelease release;
  final ReleaseAsset asset;
  final ManifestLinkSource _link;

  @override
  InstallSourceKind get kind => InstallSourceKind.repo;

  @override
  final String origin;

  @override
  Stream<List<int>> open() => _link.open();

  @override
  Future<StagedPackage> stage(
    Directory stagingBase,
    InstallCancellation cancellation,
  ) async {
    // Task 5.27: a store build resolves no manifest release (compiled out).
    if (golpoStoreSafe) throw unpackedDisabledException();
    return _link.stage(stagingBase, cancellation);
  }
}
