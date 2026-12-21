/// How a result row gets its cover (add-search-and-downloads, "Result rows
/// and covers"; design D3).
///
/// A plugin's cover address is NEVER fetched by the app UI: no `Image.network`
/// and no direct HTTP. The only path is the plugin host, which downloads it
/// under that plugin's own allowlist (HTTPS, no cookies, 2 MB cap) and hands
/// back re-encoded bytes, or nothing. Nothing means the row shows the
/// placeholder.
library;

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// Loads a plugin result's cover. Returns null for every failure; never
/// throws.
abstract interface class SearchCoverLoader {
  Future<Uint8List?> load(String pluginId, Uri url);
}

/// The loader over a running plugin host.
final class HostSearchCoverLoader implements SearchCoverLoader {
  const HostSearchCoverLoader(this._host);

  final PluginHost _host;

  @override
  Future<Uint8List?> load(String pluginId, Uri url) async {
    try {
      return (await _host.downloadResultCover(pluginId, url))?.bytes;
    } on Object {
      return null;
    }
  }
}

/// The loader used while the host is not ready: no covers.
final class NoSearchCoverLoader implements SearchCoverLoader {
  const NoSearchCoverLoader();

  @override
  Future<Uint8List?> load(String pluginId, Uri url) async => null;
}

/// The loader of the Search tab. Tests override it.
final searchCoverLoaderProvider = Provider<SearchCoverLoader>((ref) {
  final handle = ref.watch(pluginHostProvider).value;
  return handle is PluginHostReady
      ? HostSearchCoverLoader(handle.host)
      : const NoSearchCoverLoader();
});

/// Most covers kept in memory by [SearchCoverCache].
const int searchCoverCacheSize = 100;

/// Remembers the covers of recent rows so scrolling back does not download
/// them again (failures included: a plugin is not asked twice for a cover it
/// could not deliver).
final class SearchCoverCache {
  SearchCoverCache(this._loader);

  final SearchCoverLoader _loader;
  final _entries = <String, Future<Uint8List?>>{};

  Future<Uint8List?> cover(String pluginId, Uri url) {
    final key = '$pluginId\u0000$url';
    final hit = _entries.remove(key);
    if (hit != null) return _entries[key] = hit;
    final fresh = _loader.load(pluginId, url);
    _entries[key] = fresh;
    if (_entries.length > searchCoverCacheSize) {
      _entries.remove(_entries.keys.first);
    }
    return fresh;
  }
}

final searchCoverCacheProvider = Provider<SearchCoverCache>(
  (ref) => SearchCoverCache(ref.watch(searchCoverLoaderProvider)),
);
