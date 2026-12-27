import 'dart:async';

import 'package:golpo/features/plugins/providers/plugin_log_port.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// A [PluginLogPort] in memory: the log of one plugin, [entries] newest first
/// as the store lists them, and the switch of the detailed log.
class FakePluginLogPort implements PluginLogPort {
  FakePluginLogPort([List<StoredPluginLog> entries = const []])
    : entries = [...entries];

  List<StoredPluginLog> entries;
  DateTime? detailedUntil;

  int exports = 0;
  int clears = 0;
  bool failExport = false;
  bool failClear = false;
  bool failSwitch = false;

  /// What [setDetailedLog] turns it on until.
  DateTime nextEnd = DateTime.utc(2026, 12, 18, 14, 3);

  final _changes = StreamController<void>.broadcast(sync: true);

  /// Puts [entry] on top of the log, as a flush of the store does.
  void add(StoredPluginLog entry) => replace([entry, ...entries]);

  /// Makes [next] the log.
  void replace(List<StoredPluginLog> next) {
    entries = next;
    _changes.add(null);
  }

  /// The detailed log ends by itself.
  void endDetailedLog() {
    detailedUntil = null;
    _changes.add(null);
  }

  Stream<T> _watch<T>(T Function() read) => Stream.multi((out) {
    out.add(read());
    final changes = _changes.stream.listen((_) => out.add(read()));
    out.onCancel = changes.cancel;
  });

  @override
  Stream<List<StoredPluginLog>> watchLog(String pluginId) =>
      _watch(() => entries);

  @override
  Future<List<StoredPluginLog>> exportLog(String pluginId) async {
    exports++;
    if (failExport) throw StateError('db closed');
    return entries.reversed.toList();
  }

  @override
  Future<StoredPluginLog?> readLogEntry(String pluginId, int entryId) async =>
      entries.where((e) => e.id == entryId).firstOrNull;

  @override
  Future<void> clearLog(String pluginId) async {
    if (failClear) throw StateError('db closed');
    clears++;
    replace(const []);
  }

  @override
  Stream<DateTime?> watchDetailedLog(String pluginId) =>
      _watch(() => detailedUntil);

  @override
  Future<void> setDetailedLog(String pluginId, {required bool on}) async {
    if (failSwitch) throw StateError('disk full');
    detailedUntil = on ? nextEnd : null;
    _changes.add(null);
  }
}
