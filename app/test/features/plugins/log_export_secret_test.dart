// The plugin activity log, its export and the plugin's settings screen show
// none of a listener's API keys (add-librivox-debrid task 3.4;
// plugin-host-api spec "Secret settings": not in the plugin log, an error
// message or a diagnostics export; plugin-management spec "Secret setting
// rows").
//
// The log is not made up: `SecretLeakLab` (host test support) runs a real
// QuickJS plugin that reads both keys through the real `host.settings.secret`
// and logs them, sends them in a URL query, a header and a request body
// through the real fetch service to a fake HTTPS server, and throws the
// error the server echoes them in. The entries come from the real log store
// (a database file), go through the real log screen and the real export
// (`logExportText`), the details and the copy of each entry, and the saved
// bytes are searched for each key as it is,
// percent-encoded, in base64 (three alignments) and in hex.
//
// What `secret_setting_row_test.dart` already proves (the typed key is in no
// Text, semantics node or debugPrint line of the row and its sheet) is not
// repeated here; this file adds the activity log screen, its export, and the
// whole plugin detail screen with both keys set.
//
// Controls (a scan that cannot fail proves nothing): the scan finds the keys
// in the server's echo, and in the export of an entry that did NOT pass
// through the store's redaction.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io' show HttpOverrides;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/log/log_dialogs.dart';
import 'package:golpo/features/plugins/log/log_entry_screen.dart';
import 'package:golpo/features/plugins/log/log_exporter.dart';
import 'package:golpo/features/plugins/log/log_options.dart';
import 'package:golpo/features/plugins/log/plugin_log_screen.dart';
import 'package:golpo/features/plugins/log/plugin_log_text.dart';
import 'package:golpo/features/plugins/providers/plugin_log_port.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_plugin_log_port.dart';
import '../../support/plugin_log_harness.dart';
import '../../support/secret_settings_harness.dart';

final _scan = SecretScan(const [leakKeyA, leakKeyB]);

/// Lists what was read first, and reads one entry from [now].
class _LateReader extends FakePluginLogPort {
  _LateReader(super.entries);

  List<StoredPluginLog> now = const [];

  @override
  Future<StoredPluginLog?> readLogEntry(String pluginId, int entryId) async =>
      now.where((e) => e.id == entryId).firstOrNull;
}

class _Saved implements LogExporter {
  final files = <(String, Uint8List)>[];

  @override
  Future<bool> save({
    required String fileName,
    required Uint8List bytes,
  }) async {
    files.add((fileName, bytes));
    return true;
  }
}

/// A log port with what `PluginLogStore.export` returned. Database work needs
/// the real zone, so the store is read before the screen runs.
FakePluginLogPort _over(List<StoredPluginLog> exported) =>
    FakePluginLogPort(exported.reversed.toList());

Future<void> _pumpLog(
  WidgetTester tester,
  PluginLogPort port,
  _Saved exporter, {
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
        home: const Scaffold(body: PluginLogScreen(pluginId: leakPluginId)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapExport(WidgetTester tester) =>
    tapLogOption(tester, logExportKey);

/// Every text the screen holds: Text, RichText, semantics.
Future<String> _screenText(WidgetTester tester) async {
  final out = <String>[];
  for (final w in tester.widgetList<Text>(find.byType(Text))) {
    out.add(w.data ?? w.textSpan?.toPlainText() ?? '');
  }
  for (final w in tester.widgetList<RichText>(find.byType(RichText))) {
    out.add(w.text.toPlainText());
  }
  final handle = tester.ensureSemantics();
  await tester.pump();
  for (final node in find.semantics.byPredicate((_) => true).evaluate()) {
    out.addAll([node.label, node.value, node.hint, node.tooltip]);
  }
  handle.dispose();
  return out.join('\n');
}

/// The lab with both keys set and every plugin behaviour run once, with the
/// [detailed] log on or off.
Future<SecretLeakLab> _device(
  WidgetTester tester, {
  bool detailed = false,
}) async {
  // The test binding answers every HttpClient request with 400; the lab's
  // fetch goes to its own loopback server.
  HttpOverrides.global = null;
  final lab = (await tester.runAsync(SecretLeakLab.create))!;
  addTearDown(() => tester.runAsync(lab.dispose));
  final results = <String>[];
  await tester.runAsync(() async {
    await lab.setKeys();
    if (detailed) await lab.logs.detail.turnOn(leakPluginId);
    for (final mode in ['logs', 'echo-reported', 'echo-plain']) {
      results.add('$mode: ${await lab.search(mode)}');
    }
  });
  expect(lab.echoes, isNotEmpty, reason: results.join('\n'));
  return lab;
}

void main() {
  testWidgets('the activity log screen and the exported file hold none of '
      'the keys, in any form', (tester) async {
    final lab = await _device(tester);
    // Control: what the plugin was answered with does carry them.
    expect(_scan.findInText(lab.echoes.join('\n')), contains('$leakKeyA/raw'));

    final stored = (await tester.runAsync(
      () => lab.logs.export(leakPluginId),
    ))!;
    expect(stored.length, greaterThan(8));
    final exporter = _Saved();
    final port = _over(stored);
    await _pumpLog(tester, port, exporter);

    // The screen, before and after the entries scroll.
    expect(find.text(logEmptyText), findsNothing);
    var shown = await _screenText(tester);
    expect(shown, contains(redactionMarker));
    expect(_scan.findInText(shown), isEmpty, reason: shown);
    await tester.drag(find.byKey(logListKey), const Offset(0, -3000));
    await tester.pumpAndSettle();
    shown = await _screenText(tester);
    expect(_scan.findInText(shown), isEmpty, reason: shown);

    await _tapExport(tester);
    expect(port.exports, 1);
    expect(exporter.files, hasLength(1));
    final (name, bytes) = exporter.files.single;
    expect(name, 'golpo-$leakPluginId-log.txt');
    final text = utf8.decode(bytes);
    // The file really is the whole log, in the export format.
    expect(text, startsWith('Golpo plugin log: $leakPluginId\n'));
    expect(text.trimRight().split('\n').length, greaterThan(8));
    expect(text, contains('GET answered 401'));
    expect(text, contains(redactionMarker));
    expect(_scan.find(bytes), isEmpty, reason: text);
    expect(find.text(logExportSavedText), findsOneWidget);
  });

  testWidgets('control: an entry that skipped the store\'s redaction is '
      'flagged in the screen and the file', (tester) async {
    final lab = await _device(tester);
    final raw = [
      StoredPluginLog(
        id: 1,
        pluginId: leakPluginId,
        time: DateTime.utc(2026, 12, 24, 12),
        level: PluginLogLevel.error,
        message: lab.echoes.first,
        sizeBytes: 10,
        fieldsJson: jsonEncode({'key': leakKeyA}),
        callId: 1,
        entryPoint: 'search',
      ),
    ];
    final exporter = _Saved();
    await _pumpLog(tester, _over(raw), exporter);
    expect(_scan.findInText(await _screenText(tester)), isNotEmpty);
    await _tapExport(tester);
    expect(_scan.find(exporter.files.single.$2), isNotEmpty);
    expect(
      _scan.find(exporter.files.single.$2),
      containsAll(['$leakKeyA/raw', '$leakKeyB/percent']),
    );
  });

  testWidgets('each entry opened in full and copied holds none of the keys, '
      'with the detailed log on, and clearing removes them all', (
    tester,
  ) async {
    final lab = await _device(tester, detailed: true);
    final stored = (await tester.runAsync(
      () => lab.logs.export(leakPluginId),
    ))!;
    final detailed = stored.where(logEntryIsDetailed);
    expect(detailed, isNotEmpty);
    // So tall that every row and every field is built.
    final port = _over(stored);
    await _pumpLog(tester, port, _Saved(), size: const Size(390, 9000));
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add('${(call.arguments as Map)['text']}');
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    var seen = '';
    for (final entry in stored) {
      await tester.tap(find.byKey(logRowKey(entry.id)));
      await tester.pumpAndSettle();
      seen += await _screenText(tester);
      await tester.tap(find.byKey(logEntryCopyKey));
      await tester.pumpAndSettle();
      if (logEntryIsDetailed(entry)) {
        await tester.tap(find.byKey(logDialogConfirmKey));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(logEntryBackKey));
      await tester.pumpAndSettle();
    }
    expect(copied, hasLength(stored.length));
    for (final text in [seen, copied.join('\n')]) {
      expect(text, contains('Headers sent'));
      expect(text, contains(redactionMarker));
      expect(_scan.findInText(text), isEmpty, reason: text);
    }

    await tapLogOption(tester, logClearKey);
    await tester.tap(find.byKey(logDialogConfirmKey));
    await tester.pumpAndSettle();
    expect(port.clears, 1);
    expect(_scan.findInText(await _screenText(tester)), isEmpty);
    await tester.runAsync(() async {
      await lab.logs.clear(leakPluginId);
      expect(await lab.logs.export(leakPluginId), isEmpty);
    });
  });

  testWidgets('a key learned after the entry was opened is not copied', (
    tester,
  ) async {
    const late = 'learned-later-5kq9XwZ2pL7';
    final lab = await _device(tester);
    Future<List<StoredPluginLog>> read() async =>
        (await tester.runAsync(() => lab.logs.export(leakPluginId)))!;
    lab.logs.add(
      PluginLogEntry(
        pluginId: leakPluginId,
        time: DateTime.utc(2026),
        level: PluginLogLevel.info,
        message: 'got $late',
      ),
    );
    final before = await read();
    expect(before.last.message, contains(late));
    final port = _LateReader(before.reversed.toList());
    await _pumpLog(tester, port, _Saved(), size: const Size(390, 9000));
    await tester.tap(find.byKey(logRowKey(before.last.id)));
    await tester.pumpAndSettle();
    lab.registry.add(leakPluginId, late);
    port.now = await read();
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = '${(call.arguments as Map)['text']}';
        }
        return null;
      },
    );
    await tester.tap(find.byKey(logEntryCopyKey));
    await tester.pumpAndSettle();
    expect(copied, contains(redactionMarker));
    expect(copied, isNot(contains(late)));
  });

  testWidgets('the plugin detail screen with both keys set shows neither, '
      'as any text or semantics label', (tester) async {
    declareSecretSettings(
      'LibriVox',
      'torboxApiKey',
      'TorBox API key',
      'premiumizeApiKey',
      'Premiumize API key',
    );
    // Seeded as the host store holds them: the keychain only.
    await seedSecret('LibriVox', 'torboxApiKey');
    await showSecretRow(tester, 'TorBox API key');
    expect(secretRowState(tester, 'TorBox API key'), 'Set');
    // Every row of the detail list, top to bottom.
    final seen = StringBuffer();
    await tester.fling(find.byKey(detailListKey), const Offset(0, 5000), 5000);
    await tester.pumpAndSettle();
    for (var i = 0; i < 12; i++) {
      seen.writeln(await _screenText(tester));
      await tester.drag(find.byKey(detailListKey), const Offset(0, -300));
      await tester.pumpAndSettle();
    }
    expect(seen.toString(), contains('TorBox API key'));
    expect(_scan.findInText(seen.toString()), isEmpty);
    // The log lines the app printed.
    for (final line in secretTestLog) {
      expect(_scan.findInText(line), isEmpty, reason: line);
    }
  });
}
