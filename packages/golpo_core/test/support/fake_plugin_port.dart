/// A scripted [PluginSearchPort] and a recording [PluginSearchLog].
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';

/// One call the fake port received.
final class PortCall {
  PortCall(this.pluginId, this.query, this.cancel);
  final String pluginId;
  final String query;
  final CancelToken cancel;
}

/// Answers every call with [handler] after [latency] on [clock].
final class FakePluginPort implements PluginSearchPort {
  FakePluginPort({
    required this.clock,
    required this.handler,
    this.latency = Duration.zero,
  });

  final FakeClock clock;
  final Duration latency;
  PluginSearchAnswer Function(PortCall call) handler;
  final List<PortCall> calls = [];

  @override
  Future<PluginSearchAnswer> search(
    String pluginId,
    String query,
    CancelToken cancel,
  ) {
    final call = PortCall(pluginId, query, cancel);
    calls.add(call);
    final done = Completer<PluginSearchAnswer>();
    clock.schedule(latency, () {
      try {
        done.complete(handler(call));
      } on Object catch (e) {
        done.completeError(e);
      }
    });
    return done.future;
  }
}

/// One recorded log entry.
final class LogRecord {
  const LogRecord(this.pluginId, this.level, this.message, this.counts);
  final String pluginId;
  final PluginSearchLogLevel level;
  final String message;
  final Map<String, int> counts;

  @override
  String toString() => '$pluginId ${level.name}: $message $counts';
}

final class RecordingSearchLog implements PluginSearchLog {
  final List<LogRecord> entries = [];

  @override
  void add(
    String pluginId,
    PluginSearchLogLevel level,
    String message, {
    Map<String, int> counts = const {},
  }) => entries.add(LogRecord(pluginId, level, message, counts));
}

/// A valid item with id [id] and a title.
PluginBookItem testItem(String id, {String? title}) => PluginBookItem(
  id: id,
  title: title ?? 'Title $id',
  authors: const ['Author'],
  availability: const FreeAvailability(),
);

PluginSearchPageAnswer pageOf(
  Iterable<PluginBookItem> items, {
  int dropped = 0,
}) => PluginSearchPageAnswer(
  PluginSearchPage(items: List.of(items)),
  droppedCount: dropped,
);
