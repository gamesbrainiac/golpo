/// Import-time metadata enrichment in the app (task 8.9 of add-plugin-runtime;
/// design W10).
///
/// [EnrichingLibraryImporter] wraps the core importer. After an import it
/// hands the ids of the books that were added (`ImportSummary.imported`;
/// never `replaced`, never a relink) to the plugin host's enrichment service
/// without awaiting it, so an import never waits for, fails because of or
/// reports a lookup. Books with a source plugin are skipped by the service
/// itself. Every entry point (copy, link in place, folder) goes through the
/// same hook.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/import/library_importer.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// Receives the ids of freshly imported books. Must return at once.
typedef AfterImport = void Function(List<String> bookIds);

/// A [LibraryImporter] that forwards to [inner] and then calls [afterImport]
/// with the imported book ids. A failing [afterImport] is ignored.
class EnrichingLibraryImporter implements LibraryImporter {
  EnrichingLibraryImporter(this.inner, this.afterImport);

  final LibraryImporter inner;
  final AfterImport afterImport;

  @override
  Future<ImportSummary> importFiles(
    List<String> paths, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
  }) async => _enrich(
    await inner.importFiles(
      paths,
      parentId: parentId,
      cancelToken: cancelToken,
      onProgress: onProgress,
    ),
  );

  @override
  Future<ImportSummary> importLinked(
    List<LinkedSource> sources, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
  }) async => _enrich(
    await inner.importLinked(
      sources,
      parentId: parentId,
      cancelToken: cancelToken,
      onProgress: onProgress,
    ),
  );

  @override
  Future<ImportSummary> importFolder(
    String path, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
  }) async => _enrich(
    await inner.importFolder(
      path,
      parentId: parentId,
      cancelToken: cancelToken,
      onProgress: onProgress,
    ),
  );

  @override
  Future<void> cleanUpStaleImports() => inner.cleanUpStaleImports();

  ImportSummary _enrich(ImportSummary summary) {
    final ids = [for (final entry in summary.imported) entry.bookId];
    if (ids.isEmpty) return summary;
    try {
      afterImport(ids);
    } on Object {
      // Enrichment is best effort; the import already succeeded.
    }
    return summary;
  }
}

/// Hands imported books to the running host's enrichment service. Does
/// nothing while the host has not been started, is still starting or is
/// unavailable (imports then behave exactly as without plugins). Reads the
/// host provider without watching it, so an import never waits for it.
final enrichAfterImportProvider = Provider<AfterImport>((ref) {
  return (bookIds) {
    if (!ref.mounted || !ref.read(pluginHostProvider.exists)) return;
    final handle = ref.read(pluginHostProvider).value;
    if (handle is! PluginHostReady) return;
    handle.host.enrichment?.afterImport(bookIds);
  };
});
