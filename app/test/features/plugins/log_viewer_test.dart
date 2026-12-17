// The per-plugin log viewer and its export (task 6.9 of add-plugin-runtime;
// plugin-sandbox spec, "Per-plugin structured logs": "Log viewer is
// accessible").
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/log/log_exporter.dart';
import 'package:golpo/features/plugins/log/plugin_log_screen.dart';
import 'package:golpo/features/plugins/log/plugin_log_text.dart';
import 'package:golpo/features/plugins/providers/plugin_log_port.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

StoredPluginLog _entry(
  int id, {
  PluginLogLevel level = PluginLogLevel.info,
  String message = 'page 2 loaded',
  int? callId = 7,
  String? entryPoint = 'search',
  String? fieldsJson,
  bool fromHost = false,
}) => StoredPluginLog(
  id: id,
  pluginId: 'org.example.store',
  time: DateTime.utc(2026, 12, 17, 14, 3, 22),
  level: level,
  message: message,
  sizeBytes: message.length,
  callId: callId,
  entryPoint: entryPoint,
  fieldsJson: fieldsJson,
  fromHost: fromHost,
);

class _FakePort implements PluginLogPort {
  _FakePort(this.entries);

  final List<StoredPluginLog> entries;
  final changes = StreamController<List<StoredPluginLog>>.broadcast();
  int exports = 0;
  bool failExport = false;

  @override
  Stream<List<StoredPluginLog>> watchLog(String pluginId) async* {
    yield entries;
    yield* changes.stream;
  }

  @override
  Future<List<StoredPluginLog>> exportLog(String pluginId) async {
    exports++;
    if (failExport) throw StateError('db closed');
    return entries.reversed.toList();
  }
}

class _FakeExporter implements LogExporter {
  final saved = <(String, String)>[];
  bool cancel = false;
  bool fail = false;

  @override
  Future<bool> save({
    required String fileName,
    required Uint8List bytes,
  }) async {
    if (fail) throw StateError('no space');
    if (cancel) return false;
    saved.add((fileName, utf8.decode(bytes)));
    return true;
  }
}

Future<void> _pump(
  WidgetTester tester,
  _FakePort port,
  _FakeExporter exporter, {
  double textScale = 1,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        pluginLogPortProvider.overrideWithValue(port),
        pluginLogExporterProvider.overrideWithValue(exporter),
      ],
      child: MaterialApp(
        theme: GolpoTheme.dark(),
        builder: (context, page) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: page!,
        ),
        home: const Scaffold(
          body: PluginLogScreen(pluginId: 'org.example.store'),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows level, time, call, entry point and message', (
    tester,
  ) async {
    await _pump(tester, _FakePort([_entry(1)]), _FakeExporter());
    expect(find.text('page 2 loaded'), findsOneWidget);
    expect(find.text('Call 7, search'), findsOneWidget);
    expect(find.textContaining('Info  '), findsOneWidget);
  });

  testWidgets('each entry is one semantics node with level, time, message', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      _FakePort([
        _entry(2, level: PluginLogLevel.error, message: 'boom'),
        _entry(1),
      ]),
      _FakeExporter(),
    );
    final node = tester.getSemantics(find.text('boom'));
    expect(node.label, startsWith('Error, '));
    expect(
      node.label,
      contains(logTimeText(DateTime.utc(2026, 12, 17, 14, 3, 22))),
    );
    expect(node.label, endsWith('boom'));
    handle.dispose();
  });

  testWidgets('entries are shown exactly as the store returns them', (
    tester,
  ) async {
    await _pump(
      tester,
      _FakePort([_entry(1, message: 'token=[redacted] sent')]),
      _FakeExporter(),
    );
    expect(find.text('token=[redacted] sent'), findsOneWidget);
  });

  testWidgets('a long log is built lazily', (tester) async {
    final all = [for (var i = 1000; i >= 1; i--) _entry(i, message: 'm$i')];
    await _pump(tester, _FakePort(all), _FakeExporter());
    expect(find.text('m1000'), findsOneWidget);
    expect(find.text('m1'), findsNothing);
    expect(find.byType(ListView), findsOneWidget);
    final built = tester.widgetList(find.textContaining(RegExp(r'^m\d+$')));
    expect(built.length, lessThan(40));
    await tester.dragUntilVisible(
      find.text('m1'),
      find.byKey(logListKey),
      const Offset(0, -2000),
    );
    expect(find.text('m1'), findsOneWidget);
  });

  testWidgets('an empty log says so', (tester) async {
    await _pump(tester, _FakePort(const []), _FakeExporter());
    expect(find.text(logEmptyText), findsOneWidget);
  });

  testWidgets('export saves the whole log, oldest first, as text', (
    tester,
  ) async {
    final exporter = _FakeExporter();
    final port = _FakePort([
      _entry(
        2,
        level: PluginLogLevel.warn,
        message: 'slow',
        fieldsJson: '{"ms":900}',
      ),
      _entry(1, message: 'start'),
    ]);
    await _pump(tester, port, exporter);
    await tester.tap(find.byKey(logExportKey));
    await tester.pumpAndSettle();
    expect(exporter.saved, hasLength(1));
    final (name, text) = exporter.saved.single;
    expect(name, 'golpo-org.example.store-log.txt');
    final lines = text.trimRight().split('\n');
    expect(lines[0], 'Golpo plugin log: org.example.store');
    expect(lines[1], contains('INFO Call 7, search start'));
    expect(lines[2], contains('WARN Call 7, search slow {"ms":900}'));
    expect(lines[1], startsWith('2026-12-17T14:03:22.000Z'));
    expect(find.text(logExportSavedText), findsOneWidget);
  });

  testWidgets('exporting an empty log saves nothing', (tester) async {
    final exporter = _FakeExporter();
    await _pump(tester, _FakePort(const []), exporter);
    await tester.tap(find.byKey(logExportKey));
    await tester.pumpAndSettle();
    expect(exporter.saved, isEmpty);
    expect(find.text(logExportEmptyText), findsOneWidget);
  });

  testWidgets('a failed export says so and closing the dialog is silent', (
    tester,
  ) async {
    final exporter = _FakeExporter()..fail = true;
    await _pump(tester, _FakePort([_entry(1)]), exporter);
    await tester.tap(find.byKey(logExportKey));
    await tester.pumpAndSettle();
    expect(find.text(logExportFailedText), findsOneWidget);
    exporter
      ..fail = false
      ..cancel = true;
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(logExportKey));
    await tester.pumpAndSettle();
    expect(exporter.saved, isEmpty);
    expect(find.text(logExportSavedText), findsNothing);
  });

  testWidgets('320 px wide at 2x text scale with 48 dp controls', (
    tester,
  ) async {
    await _pump(
      tester,
      _FakePort([
        _entry(
          2,
          level: PluginLogLevel.error,
          message: 'x' * 400,
          entryPoint: 'resolveDownload',
        ),
        _entry(1, fromHost: true, callId: null, entryPoint: null),
      ]),
      _FakeExporter(),
      textScale: 2,
      size: const Size(320, 640),
    );
    expect(tester.takeException(), isNull);
    for (final key in [logBackKey, logExportKey]) {
      final size = tester.getSize(find.byKey(key));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    }
  });

  test('origin text covers host, call and start-up entries', () {
    expect(logOriginText(_entry(1, fromHost: true)), 'From Golpo');
    expect(
      logOriginText(_entry(1, callId: null, entryPoint: null)),
      'Starting up',
    );
    expect(logOriginText(_entry(1, entryPoint: null)), 'Call 7');
  });
}
