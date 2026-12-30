/// The cover of a confident enrichment match (add-plugin-runtime design W11,
/// task 8.8).
///
/// Plugins never download image bytes: a metadata candidate carries a
/// `coverUrl`, and the host downloads it itself. The address comes from a
/// plugin, so the download goes through the same [SecureHttpClient] as
/// `host.fetch`, limited to the allowlist of the plugin that produced the
/// candidate (HTTPS only, port 443, every redirect re-checked against that
/// allowlist, private and loopback addresses refused, gzip checked), with
/// its own bounds: [enrichmentCoverMaxBytes] and an overall
/// [enrichmentCoverTimeout].
///
/// The downloaded bytes are held in memory only. They must decode as a JPEG
/// or PNG within the pixel bound of [reencodeCover], which re-encodes them
/// as a bounded JPEG without metadata, on a worker isolate; only that
/// re-encoded image is ever written to disk. It is written to a temp name
/// under `Covers/` (an import temp name, which
/// [ImportPipeline.cleanUpStaleImports] removes after a crash) and then
/// renamed to `Covers/<book id>.jpg`. The cover is set through the
/// compare-and-set [LibraryRepository.fillMissingDetails], so a cover the
/// user set while the download ran wins: the download is skipped when the
/// book already has a cover, the file is not moved into place when one
/// appeared meanwhile or when a file already sits at the target, and the
/// file is removed again when the compare-and-set finds a cover.
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';

import '../logging/request_log.dart';
import '../policy.dart';
import '../services/host_services_directory.dart';
import '../services/secure_http_client.dart';

/// The allowlist of the installed plugin [pluginId] (its manifest's
/// `permissions.network`), or null when it is not installed. The host passes
/// the install store's record through `DomainAllowlist.fromManifest`.
typedef PluginAllowlistLookup = Future<DomainAllowlist?> Function(
  String pluginId,
);

SecureHttpClient _systemClient(DomainAllowlist allowlist) =>
    SecureHttpClient(allowlist: allowlist);

/// [reencodeCover] on a worker isolate. A top-level function, so the
/// closure sent to the isolate captures [bytes] only (a closure inside a
/// method would capture its sockets and timers, which cannot be sent).
Future<CoverImage?> _reencodeElsewhere(Uint8List bytes) =>
    Isolate.run(() => reencodeCover(bytes));

// not-a-limit: the HTTP status of a successful download
const _httpOk = 200;

/// Downloads, checks, re-encodes and stores enrichment covers. See the
/// library comment.
final class EnrichmentCoverFetcher {
  EnrichmentCoverFetcher({
    required this._allowlistOf,
    required StorageRoot storageRoot,
    this._clientFor = _systemClient,
    this._timeout = enrichmentCoverTimeout,
    this._maxBytes = enrichmentCoverMaxBytes,
    this._requests,
  }) : _resolver = StorageResolver(storageRoot);

  final PluginAllowlistLookup _allowlistOf;
  final StorageResolver _resolver;
  final PluginHttpClientFactory _clientFor;
  final Duration _timeout;
  final int _maxBytes;
  final PluginRequestLog? _requests;

  /// Downloads [url] for [pluginId] and returns it re-encoded, or null when
  /// the plugin is not installed, the request is refused or fails, the
  /// status is not 200, the body is too large, too slow or empty, or the
  /// bytes are not a usable JPEG or PNG. Never throws.
  Future<CoverImage?> download(String pluginId, Uri url) async {
    final DomainAllowlist? allowlist;
    try {
      allowlist = await _allowlistOf(pluginId);
    } on Object {
      return null;
    }
    if (allowlist == null) return null;
    final cancel = Completer<void>();
    var timedOut = false;
    final timer = Timer(_timeout, () {
      timedOut = true;
      if (!cancel.isCompleted) cancel.complete();
    });
    final trace = _requests?.begin(
      pluginId: pluginId,
      purpose: RequestPurpose.cover,
      url: '$url',
      allowlist: allowlist,
    );
    try {
      final response = await _clientFor(allowlist).send(
        SecureHttpRequest(
          url.toString(),
          maxResponseBytes: _maxBytes,
          cancelled: cancel.future,
          observer: trace,
        ),
      );
      if (response.statusCode != _httpOk) {
        response.abort();
        trace?.unusable(
          RequestCause.unexpectedStatus,
          'Golpo needs the picture itself, with status $_httpOk',
        );
        return null;
      }
      final bytes = await response.readBytes();
      trace?.bodyRead();
      if (cancel.isCompleted || bytes.isEmpty || bytes.length > _maxBytes) {
        return null;
      }
      timer.cancel();
      // Decoding a large image takes a while: keep it off this isolate.
      final cover = await _reencodeElsewhere(bytes);
      if (cover != null) trace?.answered();
      return cover;
    } on SecureHttpException catch (e) {
      // Refused, failed, too large or timed out: no cover.
      trace?.failed(e, deadline: timedOut ? _timeout : null);
      return null;
    } on Object {
      // A failed worker: no cover.
      return null;
    } finally {
      // Nothing else ended it: the answer was empty or not a picture.
      trace?.unusable(
        RequestCause.notAnImage,
        'The answer is not a JPEG or PNG picture that can be used',
      );
      timer.cancel();
      if (!cancel.isCompleted) cancel.complete();
    }
  }

  /// Gives book [bookId] the cover at [url], produced by [pluginId], when
  /// the book has none. Returns whether the cover was set. Never throws; on
  /// any failure the book and `Covers/` are left as they were.
  Future<bool> fillCover(
    LibraryRepository library,
    String bookId,
    String pluginId,
    Uri url,
  ) async {
    try {
      if (await _hasCover(library, bookId)) return false;
      final cover = await download(pluginId, url);
      if (cover == null) return false;
      return await _store(library, bookId, pluginId, cover.bytes);
    } on Object {
      return false;
    }
  }

  Future<bool> _hasCover(LibraryRepository library, String bookId) async {
    final item = await library.getItem(bookId);
    return item is! LibraryBook || item.coverPath != null;
  }

  Future<bool> _store(
    LibraryRepository library,
    String bookId,
    String pluginId,
    Uint8List jpeg,
  ) async {
    final rel = ImportLayout.coverPath(bookId);
    final dir = Directory(
      _resolver.resolve(RelativePath.parse(ImportLayout.coversDirectory)),
    );
    final temp = File(
      _resolver.resolve(
        RelativePath.parse(
          '${ImportLayout.coversDirectory}/'
          '${ImportLayout.tempPrefix}enrich-$bookId${ImportLayout.tempSuffix}',
        ),
      ),
    );
    final target = File(_resolver.resolve(rel));
    var moved = false;
    try {
      await dir.create(recursive: true);
      // `Covers/` must really be inside the storage root (no symlink out).
      final root = await Directory(_resolver.root.path).resolveSymbolicLinks();
      final real = await dir.resolveSymbolicLinks();
      if (!real.startsWith('$root${Platform.pathSeparator}')) return false;
      await temp.writeAsBytes(jpeg, flush: true);
      // A cover set meanwhile, or a file already at the target (the user's
      // cover being written), wins: ours is not moved into place.
      if (await _hasCover(library, bookId) ||
          await FileSystemEntity.type(target.path, followLinks: false) !=
              FileSystemEntityType.notFound) {
        return false;
      }
      await temp.rename(target.path);
      moved = true;
      final filled = await library.fillMissingDetails(
        bookId,
        coverPath: rel.value,
        source: DetailSource.plugin(pluginId),
      );
      if (filled.contains(MissingDetail.cover)) return true;
      // The compare-and-set found a cover. Remove our file unless the book
      // now points at this very path (then the file is the user's).
      final item = await library.getItem(bookId);
      if (item is! LibraryBook || item.coverPath != rel.value) {
        await _deleteQuietly(target);
      }
      return false;
    } on Object {
      if (moved) await _deleteQuietly(target);
      return false;
    } finally {
      await _deleteQuietly(temp);
    }
  }

  static Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on Object {
      // Left behind: a temp name is removed by the next start's clean-up.
    }
  }
}
