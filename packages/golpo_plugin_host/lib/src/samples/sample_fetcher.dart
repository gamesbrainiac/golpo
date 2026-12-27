/// Downloads the sample of a plugin that may contact any website
/// (allow-any-host design D7).
///
/// The platform's audio player resolves names and follows redirects itself,
/// so it checks neither an address nor a redirect target. For a plugin with
/// a named list the list limits where the first request goes. For one with
/// `*` nothing would, so the host downloads the sample through the same
/// [SecureHttpClient] as `host.fetch` (HTTPS, port 443, every hop and every
/// resolved address checked), bounded by [SampleLimits], and the player gets
/// the file.
library;

import 'dart:async';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';

import '../enrichment/enrichment_cover_fetcher.dart' show PluginAllowlistLookup;
import '../policy.dart';
import '../services/host_services_directory.dart';
import '../services/secure_http_client.dart';

SecureHttpClient _systemClient(DomainAllowlist allowlist) =>
    SecureHttpClient(allowlist: allowlist);

// not-a-limit: the HTTP status of a successful download
const _httpOk = 200;

/// The file name endings a player reads the format from.
const _extensions = {
  'mp3',
  'm4a',
  'm4b',
  'mp4',
  'aac',
  'ogg',
  'oga',
  'opus',
  'flac',
  'wav',
};

/// Downloads samples into temporary files. See the library comment.
final class SampleFetcher {
  SampleFetcher({
    required this._allowlistOf,
    this._clientFor = _systemClient,
    this._timeout = SampleLimits.timeout,
    this._maxBytes = SampleLimits.maxBytes,
    this._temporary,
  });

  final PluginAllowlistLookup _allowlistOf;
  final PluginHttpClientFactory _clientFor;
  final Duration _timeout;
  final int _maxBytes;
  final Directory? _temporary;

  /// Downloads [url] for [pluginId] into a new temporary file, or null when
  /// the plugin is not installed, the request is refused or fails, the
  /// status is not 200, or the body is empty, too large or too slow.
  /// Completing [cancelled] abandons the download. Never throws. The caller
  /// removes the file with [discard].
  Future<File?> download(
    String pluginId,
    Uri url, {
    Future<void>? cancelled,
  }) async {
    final cancel = Completer<void>();
    void stop([Object? _]) {
      if (!cancel.isCompleted) cancel.complete();
    }

    if (cancelled != null) unawaited(cancelled.then(stop, onError: stop));
    final timer = Timer(_timeout, stop);
    File? file;
    var complete = false;
    try {
      final allowlist = await _allowlistOf(pluginId);
      if (allowlist == null) return null;
      final response = await _clientFor(allowlist).send(
        SecureHttpRequest(
          url.toString(),
          maxResponseBytes: _maxBytes,
          cancelled: cancel.future,
        ),
      );
      if (response.statusCode != _httpOk) {
        response.abort();
        return null;
      }
      final directory = await (_temporary ?? Directory.systemTemp).createTemp(
        'golpo-sample-',
      );
      file = File('${directory.path}/sample.${_extensionOf(url)}');
      final sink = file.openWrite();
      try {
        await sink.addStream(response.body);
      } finally {
        await sink.close();
      }
      complete = !cancel.isCompleted && await file.length() > 0;
      return complete ? file : null;
    } on Object {
      // Refused, failed, too large, timed out or cancelled: no sample.
      return null;
    } finally {
      timer.cancel();
      stop();
      if (!complete && file != null) await discard(file);
    }
  }

  /// Deletes a file of [download] and its directory. Never throws.
  static Future<void> discard(File file) async {
    try {
      await file.parent.delete(recursive: true);
    } on Object {
      // Already gone, or left to the system's clean-up of temporary files.
    }
  }
}

String _extensionOf(Uri url) {
  final name = url.pathSegments.isEmpty ? '' : url.pathSegments.last;
  final dot = name.lastIndexOf('.');
  final extension = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  return _extensions.contains(extension) ? extension : 'mp3';
}
