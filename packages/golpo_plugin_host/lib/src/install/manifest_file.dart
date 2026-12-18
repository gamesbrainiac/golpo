/// Manifest-file installs (task 5.25 of add-plugin-runtime; design D15;
/// plugin-management spec, "Install from a manifest link or manifest file").
///
/// A `manifest.json` shared to the app, plus the bundle file the user then
/// picks, is a local package in its unpacked form. [ManifestFileSource]
/// takes the bytes (as streams, read chunk by chunk) of the manifest and of
/// the picked bundle, and optionally of a `signature` and an icon, and
/// stages them through the same unpacked-source adapter
/// ([UnpackedSource]) and the same [StagingInstallSource] path as a
/// manifest link (`manifest_link.dart`), so:
///
/// * the size limits are the link's: the manifest at most [maxManifestBytes],
///   the whole package at most [maxPackageBytes]; a stream is cancelled as
///   soon as it passes its limit and nothing past it is buffered;
/// * the manifest's bundle name decides the staged file name, never the name
///   of the picked file; the picked bundle is the bytes served for it, so a
///   file of another name is checked like any other;
/// * integrity is the manifest's mandatory `bundle.sha256`, checked by the
///   installer on the staged bytes: a picked file that does not match fails
///   exactly like a bad download (`package.hash-mismatch`, "damaged or has
///   been tampered with");
/// * nothing is written outside the staging directory before validation, no
///   network is used, and signed and unsigned manifests follow the trust
///   rules of the archive's code path.
///
/// The source is kind [InstallSourceKind.file] and has no update source, so
/// the "updates by hand" notice applies. The stored origin is the manifest's
/// file name only.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../policy.dart';
import 'archive_reader.dart';
import 'install_source.dart';
import 'installer.dart' show InstallCancellation;
import 'manifest_link.dart' show StagingInstallSource;
import 'unpacked_source.dart';

/// A shared `manifest.json` and the bundle file picked for it (kind
/// [InstallSourceKind.file]). Each stream is read at most once, by one
/// [stage] call.
final class ManifestFileSource implements StagingInstallSource {
  ManifestFileSource({
    required this._manifest,
    required this._bundle,
    this._signature,
    this._icon,
    String manifestName = '',
  }) : origin = boundedOrigin(manifestName);

  /// A source over bytes already in memory (they are copied).
  factory ManifestFileSource.bytes({
    required List<int> manifest,
    required List<int> bundle,
    List<int>? signature,
    List<int>? icon,
    String manifestName = '',
  }) => ManifestFileSource(
    manifest: Stream.value(Uint8List.fromList(manifest)),
    bundle: Stream.value(Uint8List.fromList(bundle)),
    signature: signature == null
        ? null
        : Stream.value(Uint8List.fromList(signature)),
    icon: icon == null ? null : Stream.value(Uint8List.fromList(icon)),
    manifestName: manifestName,
  );

  /// A source over files on the device, opened as bounded read streams.
  factory ManifestFileSource.files({
    required File manifest,
    required File bundle,
    File? signature,
    File? icon,
  }) => ManifestFileSource(
    manifest: manifest.openRead(),
    bundle: bundle.openRead(),
    signature: signature?.openRead(),
    icon: icon?.openRead(),
    manifestName: manifest.uri.pathSegments.last,
  );

  final Stream<List<int>> _manifest;
  final Stream<List<int>> _bundle;
  final Stream<List<int>>? _signature;
  final Stream<List<int>>? _icon;

  @override
  InstallSourceKind get kind => InstallSourceKind.file;

  /// The manifest's file name, bounded; never a path.
  @override
  final String origin;

  /// A manifest file has no archive; the installer uses [stage].
  @override
  Stream<List<int>> open() => Stream.error(
    UnsupportedError('a manifest file is staged, not read as an archive'),
  );

  @override
  Future<StagedPackage> stage(
    Directory stagingBase,
    InstallCancellation cancellation,
  ) async {
    // Task 5.27: the unpacked form is hidden in a store build.
    if (golpoStoreSafe) throw unpackedDisabledException();
    return UnpackedSource(
      stagingBase: stagingBase,
      fetcher: _PickedFiles(this),
    ).stage(_manifestUri, cancellation: cancellation);
  }
}

/// A made-up address for the manifest: nothing is ever requested from it,
/// the adapter only resolves the bundle's name against it.
final _manifestUri = Uri.parse('https://picked.invalid/manifest.json');

/// Serves the picked streams to the adapter at the made-up address.
final class _PickedFiles implements UnpackedFileFetcher {
  _PickedFiles(this._source);

  final ManifestFileSource _source;
  var _manifestServed = false;
  var _bundleServed = false;

  @override
  Future<UnpackedFetchResult> fetch(Uri url) async {
    final name = url.pathSegments.isEmpty ? '' : url.pathSegments.last;
    if (name == manifestEntryName && !_manifestServed) {
      _manifestServed = true;
      return _served(url, _source._manifest);
    }
    if (name == signatureEntryName) {
      final signature = _source._signature;
      return signature == null ? const FileNotFound() : _served(url, signature);
    }
    if (name.endsWith('.js') && !_bundleServed) {
      _bundleServed = true;
      return _served(url, _source._bundle);
    }
    final icon = _source._icon;
    if (icon != null && name != manifestEntryName && name.isNotEmpty) {
      return _served(url, icon);
    }
    return const FileNotFound();
  }

  FetchedFile _served(Uri url, Stream<List<int>> body) =>
      FetchedFile(finalUrl: url, body: body);
}
