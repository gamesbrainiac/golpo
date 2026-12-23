// The acquisition audit store behind "Clear acquisition history" in tests
// (add-search-and-downloads, task 2.17). One in-memory store per test; the
// screen's list and its clear both read and write it, so a restart (a new
// app over the same store) shows what the clear left behind. The durable
// part is the Drift store, covered by the core tests.
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart' show addTearDown;
import 'package:golpo/features/settings/acquisition_history_screen.dart';
import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';

import 'plugin_ui_harness.dart';

InMemoryAcquisitionAuditStore? _store;
var _ids = 0;

/// The store of the running test, created on first use.
InMemoryAcquisitionAuditStore get acquisitionClearStore {
  final existing = _store;
  if (existing != null) return existing;
  final store = InMemoryAcquisitionAuditStore(
    redact: (_, text) => text,
    newId: () => 'record-${++_ids}',
  );
  _store = store;
  addTearDown(() => _store = null);
  return store;
}

/// The overrides that put [acquisitionClearStore] behind the history screen.
List<Override> acquisitionClearOverrides() => [
  acquisitionAuditStoreProvider.overrideWith(
    (ref) async => acquisitionClearStore,
  ),
  allAcquisitionRecordsProvider.overrideWith(
    (ref) => acquisitionClearStore.list(),
  ),
];

/// One record of [outcome] for [pluginName] (its id is its name in lower
/// case, dashed); returns the record's id.
Future<String> addAcquisitionRecord({
  required String pluginName,
  required String title,
  required AcquisitionOutcome outcome,
}) async {
  final pluginId = pluginName.toLowerCase().replaceAll(' ', '-');
  final store = acquisitionClearStore;
  final attempt = await store.start(
    pluginId: pluginId,
    pluginName: pluginName,
    sourceId: title.toLowerCase(),
    title: title,
    creditCost: 1,
  );
  if (outcome != AcquisitionOutcome.pending) {
    await store.resolve(attempt.id, outcome, errorCode: 'code');
  }
  return attempt.id;
}

/// The scenario's installed plugins plus the store overrides.
List<Override> acquisitionHistoryOverrides() => [
  ...pluginScenario.overrides(),
  ...acquisitionClearOverrides(),
];
