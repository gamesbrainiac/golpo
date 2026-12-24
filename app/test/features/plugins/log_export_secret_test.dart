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
// (`logExportText`), and the saved bytes are searched for each key as it is,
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
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/log/log_exporter.dart';
import 'package:golpo/features/plugins/log/plugin_log_screen.dart';
import 'package:golpo/features/plugins/log/plugin_log_text.dart';
import 'package:golpo/features/plugins/providers/plugin_log_port.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/secret_settings_harness.dart';

final _scan = SecretScan(const [leakKeyA, leakKeyB]);

/// A log port over the real store of the lab, as `HostPluginPort` is over
/// `PluginHost.logs`: the viewer lists the stored entries, the export is the
/// store's `export`. Database work needs the real zone, so both are read
/// before the screen runs and handed over here.
class _StorePort implements PluginLogPort {
  _StorePort({required this.listed, required this.exported});

  /// What the viewer lists (the store's entries, newest first).
  final List<StoredPluginLog> listed;

  /// What `PluginLogStore.export` returned (oldest first).
  final List<StoredPluginLog> exported;

  var exports = 0;

  @override
  Stream<List<StoredPluginLog>> watchLog(String pluginId) =>
      Stream.value(listed);

  @override
  Future<List<StoredPluginLog>> exportLog(String pluginId) async {
    exports++;
    return exported;
  }
}

/// A port that returns [entries] as they are (control).
class _RawPort implements PluginLogPort {
  _RawPort(this.entries);
  final List<StoredPluginLog> entries;

  @override
  Stream<List<StoredPluginLog>> watchLog(String pluginId) =>
      Stream.value(entries.reversed.toList());

  @override
  Future<List<StoredPluginLog>> exportLog(String pluginId) async => entries;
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

Future<void> _pumpLog(
  WidgetTester tester,
  PluginLogPort port,
  _Saved exporter,
) async {
  tester.view.physicalSize = const Size(390, 844);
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

Future<void> _tapExport(WidgetTester tester) async {
  await tester.tap(find.byKey(logExportKey));
  await tester.pumpAndSettle();
}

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

/// The lab with both keys set and every plugin behaviour run once.
Future<SecretLeakLab> _device(WidgetTester tester) async {
  // The test binding answers every HttpClient request with 400; the lab's
  // fetch goes to its own loopback server.
  HttpOverrides.global = null;
  final lab = (await tester.runAsync(SecretLeakLab.create))!;
  addTearDown(() => tester.runAsync(lab.dispose));
  final results = <String>[];
  await tester.runAsync(() async {
    await lab.setKeys();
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
    final port = _StorePort(listed: stored.reversed.toList(), exported: stored);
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
    await _pumpLog(tester, _RawPort(raw), exporter);
    expect(_scan.findInText(await _screenText(tester)), isNotEmpty);
    await _tapExport(tester);
    expect(_scan.find(exporter.files.single.$2), isNotEmpty);
    expect(
      _scan.find(exporter.files.single.$2),
      containsAll(['$leakKeyA/raw', '$leakKeyB/percent']),
    );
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
