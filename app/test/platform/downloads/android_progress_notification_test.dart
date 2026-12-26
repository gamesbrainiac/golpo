@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/android_progress_notification_providers.dart';
import 'package:golpo/platform/downloads/android_progress_notification.dart';
import 'package:golpo/platform/downloads/native_transfer_engine.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../support/downloads_harness.dart';
import '../../support/progress_notification_harness.dart';

// Task 3.27 of add-search-and-downloads: the Dart side of the Android
// queue-summary progress notification (design D13, D16). The native side's
// own tests are QueueNotificationTest.kt (`bash tools/android/unit-test.sh`).

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('summary', () {
    late DownloadsScenario s;
    setUp(() => s = DownloadsScenario());

    test('one summary of the current title, bytes and queued count', () {
      final summary = buildQueueSummary(
        [
          s.item('Dracula', totalMb: 500, percent: 42),
          s.item('Emma', state: DownloadEntryState.queued),
          s.item('Persuasion', state: DownloadEntryState.waiting),
          s.item('Done', state: DownloadEntryState.finished),
        ],
        progressOn: true,
        timeLeft: (_) => const Duration(minutes: 12),
      )!;
      expect(summary.title, 'Dracula');
      expect(summary.percent, 42);
      expect(summary.text, '42% · 210 MB of 500 MB · 12 min left · 2 queued');
      expect(summary.queued, 2);
      expect(summary.actionLabel, 'Pause');
      expect(summary.toChannel(), containsPair('progress', true));
    });

    test('a preparing download is not counted and not named', () {
      final preparing = s.item(
        'Emma',
        state: DownloadEntryState.preparing,
        totalBytes: 0,
        bytesDone: 0,
        metadataJson: PreparingMetadata.encode(
          const PreparingDetail(provider: 'Premiumize', progress: 0.42),
        ),
      );
      final summary = buildQueueSummary([
        s.item('Dracula', totalMb: 500, percent: 42),
        preparing,
      ], progressOn: true)!;
      expect(summary.title, 'Dracula');
      expect(summary.queued, 0);
      expect(summary.text, isNot(contains('queued')));
      for (final text in [summary.title, summary.text]) {
        expect(text, isNot(contains('Emma')));
        expect(text, isNot(contains('Premiumize')));
      }
      // Alone, it gives no notification at all.
      expect(buildQueueSummary([preparing], progressOn: true), isNull);
      // Nor does the Pause action of the notification take it.
      expect(summary.toChannel().toString(), isNot(contains('Premiumize')));
    });

    test('unknown size: no percent, so the bar is indeterminate', () {
      final summary = buildQueueSummary([
        s.item('Dracula', totalBytes: 0, bytesDone: 10),
      ], progressOn: true)!;
      expect(summary.percent, isNull);
      expect(summary.text, isEmpty);
    });

    test('text entries and pending acquisitions are quiet', () {
      expect(
        buildQueueSummary([
          s.item('Notes', kind: DownloadKind.text),
        ], progressOn: true),
        isNull,
      );
    });

    test('nothing transferring: no notification', () {
      expect(
        buildQueueSummary([
          s.item('Emma', state: DownloadEntryState.queued),
          s.item('Paused by the tab', state: DownloadEntryState.paused),
        ], progressOn: true),
        isNull,
      );
    });

    test('paused from the notification: Resume', () {
      final paused = s.item('Dracula', state: DownloadEntryState.paused);
      final summary = buildQueueSummary(
        [paused],
        progressOn: true,
        pausedByNotification: {paused.id},
      )!;
      expect(summary.paused, isTrue);
      expect(summary.actionLabel, 'Resume');
      expect(summary.text, startsWith('Paused'));
    });

    test('progress switch off: no title or text is sent at all', () {
      final summary = buildQueueSummary([
        s.item('Dracula', percent: 42),
      ], progressOn: false)!;
      expect(summary.progressOn, isFalse);
      expect(summary.title, isEmpty);
      expect(summary.text, isEmpty);
    });

    test('the summary never carries a link, only titles and counts', () {
      final summary = buildQueueSummary([
        s.item('Dracula', percent: 42),
      ], progressOn: true)!;
      final sent = summary.toChannel().values.whereType<String>().join(' ');
      expect(sent, isNot(contains('://')));
      expect(sent, isNot(contains('?')));
    });
  });

  group('bridge', () {
    testWidgets('sends the summary at most twice a second, one notification', (
      tester,
    ) async {
      final world = progressNotificationWorld;
      final item = await world.titleAt(tester);
      expect(world.platform.shown.text, contains('12 min left'));
      final before = world.platform.published.length;
      // Ten changes within 400 ms: at most one more summary.
      for (var i = 1; i <= 10; i++) {
        world.s.controller.set([
          world.s.moved(item, item.bytesDone + i * 1000000),
          ...world.rest,
        ]);
        world.s.clock.advance(const Duration(milliseconds: 40));
        await tester.pump();
      }
      await world.bridge.settled;
      expect(world.platform.published.length, lessThanOrEqualTo(before + 1));
      await world.settle(tester);
      expect(world.platform.shown.text, startsWith('44%'));
      expect(world.platform.clears, 0);
    });

    testWidgets('Pause pauses every active title and Resume resumes them', (
      tester,
    ) async {
      final world = progressNotificationWorld;
      await world.start(tester);
      final a = world.s.item('Dracula', percent: 10);
      final b = world.s.item('Emma', percent: 20);
      final q = world.s.item('Queued', state: DownloadEntryState.queued);
      await world.setQueue(tester, [a, b, q]);

      world.platform.tap(
        const QueueNotificationAction(QueueNotificationCommand.pause),
      );
      await world.settle(tester);
      expect(world.controller.calls, ['pause:${a.id}', 'pause:${b.id}']);
      await world.setQueue(tester, [
        world.s.inState(a, DownloadEntryState.paused),
        world.s.inState(b, DownloadEntryState.paused),
        q,
      ]);
      expect(world.platform.shown.actionLabel, 'Resume');

      world.controller.calls.clear();
      world.platform.tap(
        const QueueNotificationAction(QueueNotificationCommand.resume),
      );
      await world.settle(tester);
      expect(world.controller.calls, ['resume:${a.id}', 'resume:${b.id}']);
      expect(world.bridge.pausedByNotification, isEmpty);
    });

    testWidgets(
      'a title paused in the tab is not resumed by the notification',
      (tester) async {
        final world = progressNotificationWorld;
        await world.start(tester);
        final mine = world.s.item('Mine', state: DownloadEntryState.paused);
        final a = world.s.item('Dracula', percent: 10);
        await world.setQueue(tester, [mine, a]);
        world.platform.tap(
          const QueueNotificationAction(QueueNotificationCommand.pause),
        );
        await world.settle(tester);
        await world.setQueue(tester, [
          mine,
          world.s.inState(a, DownloadEntryState.paused),
        ]);
        world.platform.tap(
          const QueueNotificationAction(QueueNotificationCommand.resume),
        );
        await world.settle(tester);
        expect(world.controller.calls, ['pause:${a.id}', 'resume:${a.id}']);
      },
    );

    testWidgets('Cancel asks first and cancels only when confirmed', (
      tester,
    ) async {
      final world = progressNotificationWorld;
      final item = await world.titleAt(tester, queued: 0);
      world.platform.tap(
        QueueNotificationAction(
          QueueNotificationCommand.confirmCancel,
          entryId: item.id,
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Cancel Dracula?'), findsOneWidget);
      expect(world.controller.calls, isEmpty);
      await tester.tap(find.text('Cancel download'));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(world.controller.calls, ['cancel:${item.id}']);
      await world.settle(tester);
      expect(world.platform.showing, isFalse);
    });

    testWidgets('a Cancel for an unknown entry opens nothing', (tester) async {
      final world = progressNotificationWorld;
      final item = await world.titleAt(tester, queued: 0);
      // An entry that is not in the queue: the summary's title is asked
      // about only when no entry is named.
      world.platform.tap(
        const QueueNotificationAction(
          QueueNotificationCommand.confirmCancel,
          entryId: 'gone',
        ),
      );
      await world.settle(tester);
      expect(world.confirmations, isEmpty);
      world.platform.tap(
        const QueueNotificationAction(QueueNotificationCommand.confirmCancel),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(world.confirmations, [item.entry.title]);
    });

    testWidgets('a Pause done by the engine without the app is applied once '
        'the queue is known', (tester) async {
      final world = progressNotificationWorld;
      final a = world.s.item('Dracula', percent: 10);
      world.s.controller.set([a]);
      world.platform.pending.add(
        QueueNotificationAction(
          QueueNotificationCommand.pause,
          transferIds: ['${a.id}/0'],
        ),
      );
      await world.start(tester);
      await world.settle(tester);
      expect(world.controller.calls, ['pause:${a.id}']);
    });

    testWidgets('the time limit says so until the app is in the foreground', (
      tester,
    ) async {
      final world = progressNotificationWorld;
      final item = await world.titleAt(tester, queued: 0);
      world.platform.timeLimit('${item.id}/0');
      await world.settle(tester);
      expect(world.platform.shown.limited, isTrue);
      // Nothing is paused or failed: WorkManager runs the work again.
      expect(world.controller.calls, isEmpty);
      await world.bridge.foregrounded();
      await world.settle(tester);
      expect(world.platform.foregroundedCalls, 1);
      expect(world.platform.shown.limited, isFalse);
    });

    testWidgets('the queue emptying removes the notification once', (
      tester,
    ) async {
      final world = progressNotificationWorld;
      final item = await world.titleAt(tester, queued: 0);
      await world.setQueue(tester, [
        world.s.inState(item, DownloadEntryState.finished),
      ]);
      await world.setQueue(tester, const []);
      expect(world.platform.clears, 1);
      expect(world.platform.showing, isFalse);
    });
  });

  group('channel', () {
    const channel = MethodChannel(nativeDownloadsChannelName);
    final calls = <MethodCall>[];

    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            if (call.method == 'takeQueueActions') {
              return [
                {
                  'action': 'pause',
                  'entryId': 'e1',
                  'ids': ['e1/0', '../x', 7],
                },
                {'action': 'delete'},
                'junk',
                {'action': 'confirmCancel', 'entryId': '../etc'},
              ];
            }
            return null;
          });
    });

    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    test('methods and their arguments', () async {
      final events = StreamController<Object?>.broadcast();
      addTearDown(events.close);
      final platform = ChannelQueueNotificationPlatform(events: events.stream);
      await platform.publish(
        const AndroidQueueSummary(progressOn: true, title: 'Dracula'),
      );
      await platform.clear();
      await platform.foregrounded();
      final pending = await platform.takePendingActions();
      expect(calls.map((c) => c.method), [
        'summary',
        'clearSummary',
        'foregrounded',
        'takeQueueActions',
      ]);
      expect((calls.first.arguments as Map)['title'], 'Dracula');
      // Malformed items and ids are dropped.
      expect(pending, hasLength(2));
      expect(pending.first.command, QueueNotificationCommand.pause);
      expect(pending.first.transferIds, ['e1/0']);
      expect(pending.last.command, QueueNotificationCommand.confirmCancel);
      expect(pending.last.entryId, isNull);
    });

    test('queue events: buttons and the time limit, nothing else', () async {
      final events = StreamController<Object?>.broadcast();
      addTearDown(events.close);
      final platform = ChannelQueueNotificationPlatform(events: events.stream);
      final actions = <QueueNotificationAction>[];
      final limits = <String>[];
      final a = platform.actions.listen(actions.add);
      final l = platform.timeLimits.listen(limits.add);
      events
        ..add({'type': 'queueAction', 'action': 'pause'})
        ..add({'type': 'queueAction', 'action': 'explode'})
        ..add({'type': 'timeLimit', 'id': 'e1/0'})
        ..add({'type': 'progress', 'id': 'e1/0'})
        ..add('junk');
      await pumpEventQueue();
      expect(actions.map((x) => x.command), [QueueNotificationCommand.pause]);
      expect(limits, ['e1/0']);
      await a.cancel();
      await l.cancel();
    });
  });

  test('off unless the native Android engine is on', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    // Host tests: not Android (the platform is read from dart:io), so no native engine.
    expect(container.read(androidProgressNotificationEnabledProvider), isFalse);
  });
}
