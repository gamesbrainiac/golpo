// Import-time enrichment in the app (task 8.9 of add-plugin-runtime; design
// W10): the importer wrapper hands imported books to the enrichment service
// without waiting for it, and an import is never affected by it.

import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/library_importer.dart';
import 'package:golpo/features/plugins/enrichment/enriching_library_importer.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// An importer whose every entry point returns [summary].
final class _FakeImporter implements LibraryImporter {
  _FakeImporter(this.summary);

  final ImportSummary summary;
  final calls = <String>[];

  @override
  Future<ImportSummary> importFiles(
    List<String> paths, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
  }) async {
    calls.add('files');
    return summary;
  }

  @override
  Future<ImportSummary> importLinked(
    List<LinkedSource> sources, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
  }) async {
    calls.add('linked');
    return summary;
  }

  @override
  Future<ImportSummary> importFolder(
    String path, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
  }) async {
    calls.add('folder');
    return summary;
  }

  @override
  Future<void> cleanUpStaleImports() async => calls.add('cleanup');
}

final class _Plugins implements EnrichmentPlugins {
  @override
  Future<List<String>> metadataPluginIds() async => ['slow'];
}

final class _Store implements BookMetadataStore {
  @override
  Future<void> save(
    String bookId,
    String pluginId,
    EnrichmentState state,
    List<PluginMetadataCandidate> candidates,
  ) async {}

  @override
  Future<BookMetadataRecord?> load(String bookId, String pluginId) async =>
      null;
}

ImportedBookEntry _entry(String id) =>
    ImportedBookEntry(bookId: id, title: id, requestIndex: 0);

void main() {
  late LibraryDatabase db;
  late DriftLibraryRepository library;

  setUp(() {
    db = LibraryDatabase(NativeDatabase.memory());
    library = DriftLibraryRepository(db);
  });
  tearDown(() => db.close());

  test('a slow lookup never delays the import, and every entry point hands '
      'over only the imported books', () async {
    final started = <String>[];
    final release = Completer<void>();
    final service = BookEnrichmentService(
      library: library,
      plugins: _Plugins(),
      store: _Store(),
      lookup: (pluginId, query) async {
        started.add(query.title);
        await release.future;
        return const GatewaySuccess([]);
      },
    );
    final one = await library.createBook(const NewBook(title: 'one'));
    final two = await library.createBook(const NewBook(title: 'two'));
    final inner = _FakeImporter(
      ImportSummary(
        imported: [_entry(one.id), _entry(two.id)],
        replaced: [_entry('replaced')],
      ),
    );
    final importer = EnrichingLibraryImporter(inner, service.afterImport);

    final summary = await importer.importFiles(['a.mp3']);
    expect(summary.imported, hasLength(2));
    // The import returned although no lookup can finish yet.
    await importer.importLinked(const []);
    await importer.importFolder('/audio');
    await importer.cleanUpStaleImports();
    expect(inner.calls, ['files', 'linked', 'folder', 'cleanup']);

    await Future<void>.delayed(const Duration(milliseconds: 50));
    // One at a time, imported books only (the replaced one never asked).
    expect(started, ['one']);
    release.complete();
    await service.whenIdle();
    expect(started, ['one', 'two']);
  });

  test('a failing enrichment does not change the import result', () async {
    final inner = _FakeImporter(ImportSummary(imported: [_entry('a')]));
    final importer = EnrichingLibraryImporter(
      inner,
      (_) => throw StateError('enrichment is broken'),
    );
    final summary = await importer.importFiles(['a.mp3']);
    expect(summary.imported.single.bookId, 'a');
  });

  test('nothing is handed over when nothing was imported', () async {
    var called = false;
    final importer = EnrichingLibraryImporter(
      _FakeImporter(ImportSummary(replaced: [_entry('r')])),
      (_) => called = true,
    );
    await importer.importFiles(['a.mp3']);
    expect(called, isFalse);
  });

  test('a host that is not started leaves the import as it is', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    // Reading the hook must not start the host.
    final after = container.read(enrichAfterImportProvider);
    after(['book']);
    expect(container.read(pluginHostProvider.exists), isFalse);
  });
}
