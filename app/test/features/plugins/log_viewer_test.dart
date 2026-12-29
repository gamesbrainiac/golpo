// The per-plugin log viewer and its export (task 6.9 of add-plugin-runtime;
// plugin-sandbox spec, "Per-plugin structured logs": "Log viewer is
// accessible").
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/log/log_dialogs.dart';
import 'package:golpo/features/plugins/log/log_entry_screen.dart';
import 'package:golpo/features/plugins/log/log_options.dart';
import 'package:golpo/features/plugins/log/plugin_log_screen.dart';
import 'package:golpo/features/plugins/log/plugin_log_text.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_plugin_log_port.dart';
import '../../support/plugin_log_harness.dart';

void main() {
  testWidgets('shows level, time, call, entry point and message', (
    tester,
  ) async {
    await pumpPluginLog(
      tester,
      FakePluginLogPort([messageEntry(1)]),
      exporter: FakeLogExporter(),
    );
    expect(find.text('page 2 loaded'), findsOneWidget);
    expect(find.text('Call 7, search'), findsOneWidget);
    expect(find.textContaining('Info  '), findsOneWidget);
  });

  testWidgets('each entry is one semantics node with level, time, message', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpPluginLog(
      tester,
      FakePluginLogPort([
        messageEntry(2, level: PluginLogLevel.error, message: 'boom'),
        messageEntry(1),
      ]),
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
    await pumpPluginLog(
      tester,
      FakePluginLogPort([messageEntry(1, message: 'token=[redacted] sent')]),
    );
    expect(find.text('token=[redacted] sent'), findsOneWidget);
  });

  testWidgets('a long log is built lazily', (tester) async {
    final all = [
      for (var i = 1000; i >= 1; i--) messageEntry(i, message: 'm$i'),
    ];
    await pumpPluginLog(
      tester,
      FakePluginLogPort(all),
      exporter: FakeLogExporter(),
    );
    expect(find.text('m1000'), findsOneWidget);
    expect(find.text('m1'), findsNothing);
    expect(find.bySubtype<CustomScrollView>(), findsOneWidget);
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
    await pumpPluginLog(
      tester,
      FakePluginLogPort(const []),
      exporter: FakeLogExporter(),
    );
    expect(find.text(logEmptyText), findsOneWidget);
  });

  testWidgets('export saves the whole log, oldest first, as text', (
    tester,
  ) async {
    final exporter = FakeLogExporter();
    final port = FakePluginLogPort([
      messageEntry(
        2,
        level: PluginLogLevel.warn,
        message: 'slow',
        fieldsJson: '{"ms":900}',
      ),
      messageEntry(1, message: 'start'),
    ]);
    await pumpPluginLog(tester, port, exporter: exporter);
    await tapLogOption(tester, logExportKey);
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
    final exporter = FakeLogExporter();
    await pumpPluginLog(
      tester,
      FakePluginLogPort(const []),
      exporter: exporter,
    );
    await tapLogOption(tester, logExportKey);
    expect(exporter.saved, isEmpty);
    expect(find.text(logExportEmptyText), findsOneWidget);
  });

  testWidgets('a failed export says so and closing the dialog is silent', (
    tester,
  ) async {
    final exporter = FakeLogExporter()..fail = true;
    await pumpPluginLog(
      tester,
      FakePluginLogPort([messageEntry(1)]),
      exporter: exporter,
    );
    await tapLogOption(tester, logExportKey);
    expect(find.text(logExportFailedText), findsOneWidget);
    exporter
      ..fail = false
      ..cancel = true;
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tapLogOption(tester, logExportKey);
    expect(exporter.saved, isEmpty);
    expect(find.text(logExportSavedText), findsNothing);
  });

  testWidgets('320 px wide at 2x text scale with 48 dp controls', (
    tester,
  ) async {
    await pumpPluginLog(
      tester,
      FakePluginLogPort([
        messageEntry(
          2,
          level: PluginLogLevel.error,
          message: 'x' * 400,
          entryPoint: 'resolveDownload',
        ),
        messageEntry(1, fromHost: true, callId: null, entryPoint: null),
      ]),
      textScale: 2,
      size: const Size(320, 640),
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(logOptionsKey));
    await tester.pumpAndSettle();
    for (final key in [logBackKey, logExportKey, logClearKey]) {
      final size = tester.getSize(find.byKey(key));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    }
  });

  test('origin text covers host, call and start-up entries', () {
    expect(logOriginText(messageEntry(1, fromHost: true)), 'From Golpo');
    expect(
      logOriginText(messageEntry(1, callId: null, entryPoint: null)),
      'Starting up',
    );
    expect(logOriginText(messageEntry(1, entryPoint: null)), 'Call 7');
  });

  group('requests', () {
    Finder filter(LogFilter f) => find.byKey(logFilterKey(f));

    testWidgets('a row says outcome, address, status, duration and cause', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpPluginLog(
        tester,
        FakePluginLogPort([
          refusedEntry(4),
          requestEntry(3, status: 429),
          requestEntry(2, more: {'count': 3, 'until': '2026-12-17T14:05:00Z'}),
          requestEntry(1, status: null, stage: 'cancelled'),
        ]),
        size: const Size(390, 1200),
      );
      expect(find.textContaining('Refused by Golpo  '), findsOneWidget);
      expect(find.byIcon(Icons.block), findsOneWidget);
      expect(find.text('Nothing was sent, 2 ms'), findsOneWidget);
      expect(
        find.text('cdn.example.net is missing from permissions.network'),
        findsOneWidget,
      );
      expect(find.textContaining('Failed  '), findsOneWidget);
      expect(find.text('Status 429, 340 ms'), findsOneWidget);
      expect(find.textContaining('too many requests'), findsOneWidget);
      expect(find.textContaining('Answered  '), findsOneWidget);
      expect(find.text('Status 200, 340 ms, 3 times in a row'), findsOneWidget);
      expect(find.textContaining('Cancelled  '), findsOneWidget);
      expect(find.text('GET api.example.org/books?…'), findsNWidgets(3));
      final node = tester.getSemantics(find.byKey(logRowKey(3)));
      expect(
        node.label,
        startsWith('Failed, GET api.example.org/books?…, Status 429, 340 ms'),
      );
      handle.dispose();
    });

    testWidgets('narrowing says how many and what failed means; a cancelled '
        'request did not fail', (tester) async {
      await pumpPluginLog(
        tester,
        FakePluginLogPort([
          messageEntry(4, level: PluginLogLevel.error, message: 'boom'),
          requestEntry(3, status: null, stage: 'cancelled'),
          requestEntry(2, status: 400),
          requestEntry(1, status: 399),
        ]),
      );
      expect(find.text('All (4)'), findsOneWidget);
      expect(find.text(logFailedMeaning), findsNothing);
      await tester.tap(filter(LogFilter.requests));
      await tester.pumpAndSettle();
      expect(find.text('boom'), findsNothing);
      expect(find.byKey(logRowKey(3)), findsOneWidget);
      await tester.tap(find.text('Failed requests (1)'));
      await tester.pumpAndSettle();
      expect(find.text(logFailedMeaning), findsOneWidget);
      expect(find.byKey(logRowKey(2)), findsOneWidget);
      expect(find.byKey(logRowKey(1)), findsNothing);
      expect(find.byKey(logRowKey(3)), findsNothing);
    });

    testWidgets('an empty choice says so', (tester) async {
      await pumpPluginLog(tester, FakePluginLogPort([messageEntry(1)]));
      await tester.tap(filter(LogFilter.failed));
      await tester.pumpAndSettle();
      expect(find.text('No failed requests'), findsOneWidget);
    });

    testWidgets('entries that the host could not show count as failed', (
      tester,
    ) async {
      await pumpPluginLog(
        tester,
        FakePluginLogPort([
          StoredPluginLog(
            id: 1,
            pluginId: logPluginId,
            time: DateTime.utc(2026),
            level: PluginLogLevel.warn,
            message: '5 request entries were dropped before storage',
            sizeBytes: 1,
            fromHost: true,
            isRequest: true,
          ),
        ]),
      );
      await tester.tap(filter(LogFilter.failed));
      await tester.pumpAndSettle();
      expect(find.byKey(logRowKey(1)), findsOneWidget);
    });

    testWidgets('the list stands still while somebody reads and follows at '
        'the top', (tester) async {
      final port = FakePluginLogPort([
        for (var i = 1500; i >= 1; i--)
          i.isEven ? requestEntry(i) : messageEntry(i, message: 'm$i'),
      ]);
      await pumpPluginLog(tester, port);
      final built = tester.widgetList(
        find.byWidgetPredicate((w) => '${w.key}'.startsWith("[<'log-")),
      );
      expect(built, isNotEmpty);
      expect(built.length, lessThan(40));

      port.add(messageEntry(1501, message: 'at the top'));
      await tester.pumpAndSettle();
      expect(find.text('at the top'), findsOneWidget);
      expect(find.byKey(logNewEntriesKey), findsNothing);

      await tester.drag(find.byKey(logListKey), const Offset(0, -900));
      await tester.pumpAndSettle();
      final row = find.text('m1489');
      final before = tester.getTopLeft(row);
      for (var i = 1502; i <= 1506; i++) {
        port.add(requestEntry(i, status: 404));
        await tester.pumpAndSettle();
      }
      expect(tester.getTopLeft(row), before);
      expect(find.text('Show 5 new entries'), findsOneWidget);
      await tester.tap(find.byKey(logNewEntriesKey));
      await tester.pumpAndSettle();
      expect(find.byKey(logRowKey(1506)), findsOneWidget);
      expect(find.byKey(logNewEntriesKey), findsNothing);
    });

    testWidgets('an entry that hides more when read again does so also while '
        'the list stands still', (tester) async {
      final port = FakePluginLogPort([
        for (var i = 60; i >= 1; i--) messageEntry(i, message: 'word$i'),
      ]);
      await pumpPluginLog(tester, port);
      await tester.drag(find.byKey(logListKey), const Offset(0, -900));
      await tester.pumpAndSettle();
      final seen = tester
          .widgetList<Text>(find.textContaining(RegExp(r'^word\d+$')))
          .first
          .data!;
      port.replace([
        messageEntry(61, message: 'newer'),
        for (final e in port.entries)
          e.message == seen ? messageEntry(e.id, message: '[redacted]') : e,
      ]);
      await tester.pumpAndSettle();
      expect(find.text(seen), findsNothing);
      expect(find.text('[redacted]'), findsOneWidget);
    });

    Future<void> openFirst(
      WidgetTester tester,
      StoredPluginLog entry, {
      FakePluginLogPort? port,
    }) async {
      await pumpPluginLog(tester, port ?? FakePluginLogPort([entry]));
      await tester.tap(find.byKey(logRowKey(entry.id)));
      await tester.pumpAndSettle();
    }

    testWidgets('opening one shows all it holds, by keyboard too', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(600, 4000);
      await pumpPluginLog(
        tester,
        FakePluginLogPort([detailedEntry(1)]),
        size: const Size(600, 4000),
      );
      // Back, options, three choices, the row.
      for (var i = 0; i < 6; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(LogEntryScreen), findsOneWidget);
      for (final text in [
        'https://api.example.org/books?q=emma',
        '404 (Failed)',
        '340 ms',
        'The server has nothing at this address (not found)',
        'Call 7, search',
        '1,200 bytes',
        'Headers sent',
        '[redacted]',
        'a=[redacted]',
        'b=[redacted]',
        '{"query":"emma"}',
        '{"error":"no such book"}',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      await tester.tap(find.byKey(logEntryBackKey));
      await tester.pumpAndSettle();
      expect(find.byType(LogEntryScreen), findsNothing);
    });

    test('a missing body says why in plain words', () {
      String body(String? note, {int received = 9}) => logEntrySections(
        detailedEntry(
          1,
          more: {'responseBodyNote': ?note, 'received': received},
        ),
      ).last.text!;
      expect(body('sign-in'), contains('part of a sign-in'));
      expect(body('secret'), contains('holds a secret'));
      expect(body('binary'), contains('not text'));
      expect(body('too-large'), contains('too large'));
      expect(body(null), contains('not read to its end'));
      expect(body(null, received: 0), contains('no contents arrived'));
      expect(
        logEntrySections(requestEntry(1)).last.text,
        contains('turn on the detailed log'),
      );
      expect(
        logEntrySections(refusedEntry(1)).last.text,
        contains('nothing was sent'),
      );
      expect(
        logEntrySections(requestEntry(1, purpose: 'cover')).last.text,
        contains('never keeps'),
      );
    });

    testWidgets('a message opens with its fields', (tester) async {
      await openFirst(tester, messageEntry(1, fieldsJson: '{"ms":900}'));
      expect(find.text('{"ms":900}'), findsOneWidget);
    });

    group('copy', () {
      late List<String> copied;

      void listen(WidgetTester tester) {
        copied = [];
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
      }

      Future<void> tapCopy(WidgetTester tester) async {
        await tester.tap(find.byKey(logEntryCopyKey));
        await tester.pumpAndSettle();
      }

      testWidgets('takes every field, without a question when nothing of the '
          'detailed log is in it', (tester) async {
        listen(tester);
        await openFirst(tester, refusedEntry(1));
        await tapCopy(tester);
        expect(find.byKey(logDialogKey), findsNothing);
        expect(find.text(logCopiedText), findsOneWidget);
        expect(copied.single, contains('Address: https://cdn.example.net/'));
        expect(copied.single, contains('refused, host-not-in-manifest'));
        expect(copied.single, contains('Ended: 2026-12-17T14:03:22.000Z'));
      });

      testWidgets('of detailed contents warns first', (tester) async {
        listen(tester);
        await openFirst(tester, detailedEntry(1));
        await tapCopy(tester);
        expect(find.text(logPersonalTitle), findsOneWidget);
        expect(copied, isEmpty);
        await tester.tap(find.byKey(logDialogCancelKey));
        await tester.pumpAndSettle();
        expect(copied, isEmpty);
        await tapCopy(tester);
        await tester.tap(find.byKey(logDialogConfirmKey));
        await tester.pumpAndSettle();
        expect(copied.single, contains('accept: */*'));
        expect(copied.single, contains('{"error":"no such book"}'));
      });

      testWidgets('of an entry that is gone says so', (tester) async {
        listen(tester);
        final port = FakePluginLogPort([refusedEntry(1)]);
        await openFirst(tester, port.entries.single, port: port);
        port.replace(const []);
        await tester.pumpAndSettle();
        await tapCopy(tester);
        expect(copied, isEmpty);
        expect(find.text(logEntryGoneText), findsOneWidget);
      });
    });

    testWidgets('export warns only when detailed contents are in it, and '
        'cancelling saves nothing', (tester) async {
      final port = FakePluginLogPort([requestEntry(1)]);
      final exporter = FakeLogExporter();
      await pumpPluginLog(tester, port, exporter: exporter);
      await tapLogOption(tester, logExportKey);
      expect(find.byKey(logDialogKey), findsNothing);
      expect(exporter.saved, hasLength(1));
      port.add(detailedEntry(2));
      await tester.pumpAndSettle();
      await tapLogOption(tester, logExportKey);
      expect(find.text(logPersonalTitle), findsOneWidget);
      await tester.tap(find.byKey(logDialogCancelKey));
      await tester.pumpAndSettle();
      expect(exporter.saved, hasLength(1));
      expect(find.text(logExportNote), findsOneWidget);
    });

    testWidgets('clear asks first, and says when it fails', (tester) async {
      final port = FakePluginLogPort([requestEntry(1)])..failClear = true;
      await pumpPluginLog(tester, port);
      await tapLogOption(tester, logClearKey);
      expect(find.text(logClearBody), findsOneWidget);
      await tester.tap(find.byKey(logDialogCancelKey));
      await tester.pumpAndSettle();
      expect(find.byKey(logRowKey(1)), findsOneWidget);
      await tapLogOption(tester, logClearKey);
      await tester.tap(find.byKey(logDialogConfirmKey));
      await tester.pumpAndSettle();
      expect(find.text(logClearFailedText), findsOneWidget);
      port.failClear = false;
      await tapLogOption(tester, logClearKey);
      await tester.tap(find.byKey(logDialogConfirmKey));
      await tester.pumpAndSettle();
      expect(port.clears, 1);
      expect(find.byKey(logRowKey(1)), findsNothing);
      expect(find.text(logEmptyText), findsOneWidget);
    });

    testWidgets('the detailed log says what it adds, when it ends, and ends '
        'by itself', (tester) async {
      final port = FakePluginLogPort();
      await pumpPluginLog(tester, port);
      expect(find.text(logOptionsSummary(null)), findsOneWidget);
      await tapLogOption(tester, logDetailedKey);
      expect(port.detailedUntil, port.nextEnd);
      expect(find.text(logOptionsSummary(port.nextEnd)), findsOneWidget);
      expect(
        find.textContaining('On until ${logTimeText(port.nextEnd)}'),
        findsOneWidget,
      );
      expect(logDetailedMeaning, contains('personal data'));
      expect(logDetailedMeaning, contains('24 hours'));
      port.endDetailedLog();
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byKey(logDetailedKey)).value,
        isFalse,
      );
      port.failSwitch = true;
      await tapLogOption(tester, logDetailedKey);
      expect(find.text(logDetailedFailedText), findsOneWidget);
    });
  });
}
