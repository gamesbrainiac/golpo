import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/log/log_exporter.dart';
import 'package:golpo/features/plugins/log/log_options.dart';
import 'package:golpo/features/plugins/log/plugin_log_screen.dart';
import 'package:golpo/features/plugins/providers/plugin_log_port.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_plugin_log_port.dart';

const logPluginId = 'org.example.store';

/// A message of plugin code.
StoredPluginLog messageEntry(
  int id, {
  PluginLogLevel level = PluginLogLevel.info,
  String message = 'page 2 loaded',
  int? callId = 7,
  String? entryPoint = 'search',
  String? fieldsJson,
  bool fromHost = false,
}) => StoredPluginLog(
  id: id,
  pluginId: logPluginId,
  time: DateTime.utc(2026, 12, 17, 14, 3, 22),
  level: level,
  message: message,
  sizeBytes: message.length,
  callId: callId,
  entryPoint: entryPoint,
  fieldsJson: fieldsJson,
  fromHost: fromHost,
);

/// A request entry with the fields of `request_log.dart`; [more] adds to
/// them. The level is the one the host gives it.
StoredPluginLog requestEntry(
  int id, {
  String url = 'https://api.example.org/books?q=emma',
  String purpose = 'fetch',
  int? status = 200,
  int? ms = 340,
  String? stage,
  String? cause,
  String? detail,
  Map<String, Object?> more = const {},
}) {
  final fields = <String, Object?>{
    'kind': 'request',
    'v': 1,
    'purpose': purpose,
    'method': 'GET',
    'url': url,
    'status': ?status,
    'sent': 0,
    'received': status == null ? 0 : 1200,
    'ms': ?ms,
    'stage': ?stage,
    'cause': ?cause,
    'detail': ?detail,
    ...more,
  };
  return StoredPluginLog(
    id: id,
    pluginId: logPluginId,
    time: DateTime.utc(2026, 12, 17, 14, 3, 22),
    level: stage != null && stage != 'cancelled'
        ? PluginLogLevel.error
        : (status ?? 0) >= 400
        ? PluginLogLevel.warn
        : PluginLogLevel.info,
    message: 'GET $url',
    sizeBytes: 100,
    callId: 7,
    entryPoint: 'search',
    fieldsJson: jsonEncode(fields),
    fromHost: true,
    isRequest: true,
  );
}

/// A request to a host that the manifest does not list.
StoredPluginLog refusedEntry(int id) => requestEntry(
  id,
  url:
      'https://cdn.example.net/covers/a-very-long-file-name-without-a-break-'
      '0123456789012345678901234567890123456789.json?size=large',
  status: null,
  ms: 2,
  stage: 'refused',
  cause: 'host-not-in-manifest',
  detail: 'cdn.example.net is missing from permissions.network',
);

/// A request with headers and contents of the detailed log.
StoredPluginLog detailedEntry(
  int id, {
  Map<String, Object?> more = const {
    'requestBody': '{"query":"emma"}',
    'responseBody': '{"error":"no such book"}',
  },
}) => requestEntry(
  id,
  status: 404,
  more: {
    'contentType': 'application/json',
    'sent': 16,
    'requestHeaders': {'accept': '*/*', 'authorization': '[redacted]'},
    'responseHeaders': {
      'content-type': 'application/json',
      'set-cookie': ['a=[redacted]', 'b=[redacted]'],
    },
    ...more,
  },
);

class FakeLogExporter implements LogExporter {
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

/// The log screen over [port].
Future<void> pumpPluginLog(
  WidgetTester tester,
  FakePluginLogPort port, {
  FakeLogExporter? exporter,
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
        pluginLogExporterProvider.overrideWithValue(
          exporter ?? FakeLogExporter(),
        ),
      ],
      child: MaterialApp(
        theme: GolpoTheme.dark(),
        debugShowCheckedModeBanner: false,
        builder: (context, page) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: page!,
        ),
        home: const Scaffold(body: PluginLogScreen(pluginId: logPluginId)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Opens the options when they are closed, then taps [key] in them.
Future<void> tapLogOption(WidgetTester tester, Key key) async {
  await tester.drag(find.byKey(logListKey), const Offset(0, 99999));
  await tester.pumpAndSettle();
  if (find.byKey(key).hitTestable().evaluate().isEmpty) {
    await tester.tap(find.byKey(logOptionsKey));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(find.byKey(key));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

/// The labels a screen reader visits, in order.
List<String> spokenLabels(WidgetTester tester) => [
  for (final node in tester.semantics.simulatedAccessibilityTraversal())
    if (node.label.isNotEmpty) node.label,
];

/// The log of the current scenario.
late FakePluginLogPort scenarioLog;
late FakeLogExporter scenarioLogExporter;

void startLogScenario(List<StoredPluginLog> entries) {
  scenarioLog = FakePluginLogPort(entries);
  scenarioLogExporter = FakeLogExporter();
}
