import 'dart:convert';

import 'package:golpo/features/plugins/log/plugin_log_text.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// A listed entry with its request, which is read once.
final class LogItem {
  LogItem(this.entry);

  final StoredPluginLog entry;
  late final PluginRequestInfo? request = PluginRequestInfo.of(entry);

  int get id => entry.id;

  bool isListedBy(LogFilter filter) => switch (filter) {
    LogFilter.all => true,
    LogFilter.requests => entry.isRequest,
    LogFilter.failed =>
      request?.failed ??
          // The host could not show the fields, or dropped entries unseen.
          (entry.isRequest && entry.level != PluginLogLevel.info),
  };

  /// Whether [other], the same entry read later, only counts more equal
  /// requests in a row.
  bool _onlyCountsMore(LogItem other) {
    if (identical(this, other)) return true;
    return entry.isRequest &&
        entry.level == other.entry.level &&
        _withoutCount(entry) == _withoutCount(other.entry);
  }

  static String? _withoutCount(StoredPluginLog entry) {
    final fields = entry.fields;
    if (fields == null) return entry.message;
    return jsonEncode({
      for (final MapEntry(:key, :value) in fields.entries)
        if (!const {'ms', 'count', 'until'}.contains(key)) key: value,
    });
  }
}

/// What the list shows, newest first. At the top it follows the log; once the
/// reader has scrolled ([hold]) the same entries stay in their places, however
/// many are written, until [follow].
final class LogItems {
  List<StoredPluginLog> _source = const [];
  List<LogItem> _latest = const [];
  List<LogItem>? _held;

  /// The items that are shown.
  List<LogItem> get shown => _held ?? _latest;

  /// Entries written since [hold] that [filter] would list.
  int newer(LogFilter filter) {
    final held = _held;
    if (held == null) return 0;
    final top = held.first.id;
    return _latest
        .takeWhile((i) => i.id > top)
        .where((i) => i.isListedBy(filter))
        .length;
  }

  /// Takes the log as the store returned it now.
  void update(List<StoredPluginLog> log) {
    if (identical(log, _source)) return;
    _source = log;
    final known = {for (final i in _latest) i.id: i};
    _latest = [
      for (final e in log)
        if (known[e.id] case final i?
            when i.entry.message == e.message &&
                i.entry.fieldsJson == e.fieldsJson)
          i
        else
          LogItem(e),
    ];
    final held = _held;
    if (held == null) return;
    final now = {for (final i in _latest) i.id: i};
    // Cleared: nothing of what was held is left.
    if (!held.any((i) => now.containsKey(i.id))) {
      _held = null;
      return;
    }
    _held = [
      for (final i in held)
        if (now[i.id] case final later? when !i._onlyCountsMore(later))
          // Read again, it hides more (a secret learned since).
          later
        else
          i,
    ];
  }

  /// Keeps what is shown.
  void hold() {
    if (_latest.isNotEmpty) _held ??= _latest;
  }

  /// Shows the newest again.
  void follow() => _held = null;

  bool get isHeld => _held != null;
}
