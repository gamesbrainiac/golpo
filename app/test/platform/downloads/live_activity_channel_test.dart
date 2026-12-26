@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_policy.dart';
import 'package:golpo/platform/downloads/live_activity_channel.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../support/downloads_harness.dart';
import '../../support/live_activity_harness.dart';

// Task 3.32 of add-search-and-downloads: the Dart side of the iOS download
// Live Activity. The Swift side is checked by `make test-ios-rules`.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LiveActivityWorld w;
  late DownloadsScenario s;
  late FakeLiveActivityPlatform p;

  setUp(() {
    w = LiveActivityWorld();
    s = w.s;
    p = w.platform;
  });

  group('state', () {
    test('title, phase, sizes and queued count only', () async {
      final item = s.item('Dracula', totalMb: 500, percent: 42);
      await w.setQueue([
        item,
        s.item('Emma', state: DownloadEntryState.queued),
        s.item('Persuasion', state: DownloadEntryState.waiting),
        s.item('Done', state: DownloadEntryState.finished),
      ]);
      expect(p.started, hasLength(1));
      final map = p.started.single.toChannel();
      expect(map.keys.toSet(), {
        'title',
        'phase',
        'bytesDone',
        'totalBytes',
        'secondsLeft',
        'queued',
        'entryId',
      });
      expect(map['title'], 'Dracula');
      expect(map['phase'], 'downloading');
      expect(map['bytesDone'], 210000000);
      expect(map['totalBytes'], 500000000);
      expect(map['queued'], 2);
      expect(map['entryId'], item.id);
    });

    test('the sent state never holds an address, a key or a path', () async {
      final item = s.item(
        'Dracula',
        pluginId: 'secret-plugin-key',
        itemId: 'https://example.invalid/a?token=abc',
        source: 'Premiumize',
        message: 'sign in as me@example.invalid',
      );
      await w.setQueue([item]);
      final text = p.started.single.toChannel().toString();
      for (final bad in [
        'secret-plugin-key',
        'https',
        'token',
        'Premiumize',
        'me@example',
        '/',
        item.entry.bookId,
      ]) {
        expect(text, isNot(contains(bad)), reason: bad);
      }
    });

    test('a size that is not known has no percent', () {
      final state = buildLiveActivityState([
        s.item('Dracula', totalBytes: 0, bytesDone: 10),
      ])!;
      expect(state.percent, isNull);
      expect(state.totalBytes, 0);
    });

    test('text entries and pending acquisitions are quiet', () async {
      await w.setQueue([
        s.item('Notes', kind: DownloadKind.text),
        s.item('Emma', state: DownloadEntryState.queued),
      ]);
      // Only a waiting audiobook: nothing moves, so no activity starts.
      expect(p.started, isEmpty);
    });

    test('preparing is not counted and starts nothing', () async {
      final preparing = s.item('Emma', state: DownloadEntryState.preparing);
      await w.setQueue([preparing]);
      expect(p.calls.where((c) => c != 'end'), isEmpty);
      await w.setQueue([s.item('Dracula'), preparing]);
      expect(p.started.single.title, 'Dracula');
      expect(p.started.single.queued, 0);
    });
  });

  group('capability and switch', () {
    test('Live Activities disabled: none requested, downloads go on', () async {
      p.available = LiveActivityAvailability.disabled;
      final item = s.item('Dracula', percent: 10);
      await w.setQueue([item]);
      await w.setQueue([s.moved(item, 60000000)]);
      expect(p.count('start'), 0);
      expect(p.count('update'), 0);
    });

    test('unsupported: none requested', () async {
      p.available = LiveActivityAvailability.unsupported;
      await w.setQueue([s.item('Dracula')]);
      expect(p.count('start'), 0);
    });

    test('allowed again: asked for once the app returns', () async {
      p.available = LiveActivityAvailability.disabled;
      await w.setQueue([s.item('Dracula')]);
      p.available = LiveActivityAvailability.available;
      await w.bridge.foregrounded();
      expect(p.count('start'), 1);
    });

    test('the switch off: no activity', () async {
      w.progressOn = false;
      await w.setQueue([s.item('Dracula')]);
      expect(p.count('start'), 0);
    });

    test('turning the switch off ends a running one', () async {
      await w.setQueue([s.item('Dracula')]);
      expect(p.showing, isTrue);
      w.progressOn = false;
      w.bridge.recheck();
      await w.settle();
      expect(p.showing, isFalse);
      expect(p.ends.single, isNull);
      // And it stays off while the download goes on.
      await w.setQueue([s.item('Dracula', percent: 50)]);
      expect(p.count('start'), 1);
    });
  });

  group('updates', () {
    test('1% steps while the app runs', () async {
      final item = s.item('Dracula', totalMb: 100, percent: 10);
      await w.setQueue([item]);
      await w.setQueue([s.moved(item, 10400000)]);
      await w.setQueue([s.moved(item, 10900000)]);
      expect(p.updates, isEmpty, reason: 'still 10%');
      await w.setQueue([s.moved(item, 11000000)]);
      expect(p.updates.map((u) => u.percent), [11]);
      await w.setQueue([s.moved(item, 11900000)]);
      await w.setQueue([s.moved(item, 12000000)]);
      expect(p.updates.map((u) => u.percent), [11, 12]);
    });

    test('an unknown size changes in coarse steps', () async {
      final item = s.item('Dracula', totalBytes: 0, bytesDone: 0);
      await w.setQueue([item]);
      await w.setQueue([s.moved(item, 1000)]);
      expect(p.updates, isEmpty);
      await w.setQueue([
        s.moved(item, DownloadsPolicy.liveActivityUnknownSizeStep),
      ]);
      expect(p.updates, hasLength(1));
      expect(p.updates.single.percent, isNull);
    });

    test(
      'the next book replaces the title; the queued count follows',
      () async {
        final a = s.item('Dracula');
        final b = s.item('Emma', state: DownloadEntryState.queued);
        await w.setQueue([a, b]);
        expect(p.started.single.queued, 1);
        await w.setQueue([
          s.inState(a, DownloadEntryState.finished),
          s.inState(b, DownloadEntryState.active),
        ]);
        expect(p.updates.single.title, 'Emma');
        expect(p.updates.single.queued, 0);
        expect(p.count('start'), 1, reason: 'one activity for the queue');
      },
    );

    test('all paused: the activity shows paused', () async {
      final a = s.item('Dracula', percent: 30);
      await w.setQueue([a]);
      await w.setQueue([s.inState(a, DownloadEntryState.paused)]);
      expect(p.updates.single.phase, LiveActivityPhase.paused);
      expect(p.updates.single.secondsLeft, isNull);
    });

    test('a failing channel never disturbs the queue', () async {
      p.failWith = PlatformException(code: 'x', message: 'https://secret');
      final item = s.item('Dracula', totalMb: 100);
      await w.setQueue([item]);
      p.failWith = null;
      await w.setQueue([s.moved(item, 50000000)]);
      // The failed call was not believed; the next change asks again.
      expect(p.count('start'), 1);
      expect(p.showing, isTrue);
    });
  });

  group('suspended app', () {
    late LiveActivityWorld bg;
    late FakeLiveActivityPlatform bp;
    late DownloadsScenario bs;

    setUp(() async {
      bg = w; // started in the foreground, then sent to the background
      bs = s;
      bp = p;
    });

    test('only file boundaries change it', () async {
      final item = bs.item('Dracula', totalMb: 100, percent: 10);
      await bg.setQueue([item]);
      bg.bridge.backgrounded();
      await bg.setQueue([bs.moved(item, 40000000)]);
      await bg.setQueue([bs.moved(item, 60000000)]);
      expect(bp.updates, isEmpty, reason: 'between file completions');
      await bg.setQueue([bs.moved(item, 70000000, filesDone: 1)]);
      expect(bp.updates.map((u) => u.percent), [70]);
      await bg.setQueue([bs.moved(item, 80000000, filesDone: 1)]);
      expect(bp.updates, hasLength(1));
    });

    test('on return it shows the true progress', () async {
      final item = bs.item('Dracula', totalMb: 100, percent: 10);
      await bg.setQueue([item]);
      bg.bridge.backgrounded();
      await bg.setQueue([bs.moved(item, 60000000)]);
      expect(bp.updates, isEmpty);
      await bg.bridge.foregrounded();
      expect(bp.updates.map((u) => u.percent), [60]);
    });

    test(
      'ended meanwhile: not requested in the background, requested on return',
      () async {
        final item = bs.item('Dracula', totalMb: 100, percent: 10);
        await bg.setQueue([item]);
        bg.bridge.backgrounded();
        bp.nextUpdate = LiveActivityUpdate.gone;
        await bg.setQueue([bs.moved(item, 40000000, filesDone: 1)]);
        expect(
          bp.count('start'),
          1,
          reason: 'the system only allows it in front',
        );
        await bg.setQueue([bs.moved(item, 50000000, filesDone: 1)]);
        expect(bp.count('start'), 1);
        await bg.bridge.foregrounded();
        expect(bp.count('start'), 2);
        expect(bp.started.last.percent, 50);
      },
    );

    test('started in the background: nothing until the app returns', () async {
      final late = LiveActivityWorld(foreground: false);
      await late.setQueue([late.s.item('Dracula')]);
      expect(late.platform.count('start'), 0);
      await late.bridge.foregrounded();
      expect(late.platform.count('start'), 1);
    });
  });

  group('time limit and budget', () {
    test('the system ended it in front: a new one is requested', () async {
      final item = s.item('Dracula', totalMb: 100, percent: 10);
      await w.setQueue([item]);
      p.nextUpdate = LiveActivityUpdate.gone;
      await w.setQueue([s.moved(item, 20000000)]);
      expect(p.count('start'), 2);
      expect(p.started.last.percent, 20);
    });

    test('a foreground app renews before the 8 hours are over', () async {
      final item = s.item('Dracula', totalMb: 100, percent: 10);
      await w.setQueue([item]);
      s.clock.advance(
        DownloadsPolicy.liveActivityLifetime -
            DownloadsPolicy.liveActivityRenewMargin -
            const Duration(minutes: 1),
      );
      await w.setQueue([s.moved(item, 20000000)]);
      expect(p.count('end'), 0);
      s.clock.advance(const Duration(minutes: 2));
      await w.setQueue([s.moved(item, 30000000)]);
      expect(p.count('end'), 1);
      expect(p.ends.single, isNull);
      expect(p.count('start'), 2);
      expect(p.started.last.percent, 30);
    });

    test('a suspended app ends it at the limit, not before', () async {
      final item = s.item('Dracula', totalMb: 100, percent: 10);
      await w.setQueue([item]);
      w.bridge.backgrounded();
      s.clock.advance(
        DownloadsPolicy.liveActivityLifetime - const Duration(minutes: 5),
      );
      await w.setQueue([s.moved(item, 20000000, filesDone: 1)]);
      expect(p.count('end'), 0);
      s.clock.advance(const Duration(minutes: 6));
      await w.setQueue([s.moved(item, 30000000, filesDone: 2)]);
      expect(p.count('end'), 1);
      expect(p.count('start'), 1);
      await w.bridge.foregrounded();
      expect(p.count('start'), 2, reason: 'asked for again on return');
    });
  });

  group('swiped away', () {
    test('not started again in the same run, again in the next', () async {
      final item = s.item('Dracula', totalMb: 100, percent: 10);
      await w.setQueue([item]);
      p.nextUpdate = LiveActivityUpdate.dismissed;
      await w.setQueue([s.moved(item, 20000000)]);
      await w.setQueue([s.moved(item, 30000000)]);
      await w.bridge.foregrounded();
      expect(p.count('start'), 1);
      expect(p.updates, hasLength(1));
      // The queue goes quiet, then a new run begins.
      await w.setQueue([s.inState(item, DownloadEntryState.finished)]);
      await w.setQueue([s.item('Emma')]);
      expect(p.count('start'), 2);
    });
  });

  group('ending', () {
    test('queue empties: the last finished title, then it ends', () async {
      final a = s.item('Dracula', totalMb: 100, percent: 50);
      await w.setQueue([a]);
      await w.setQueue([s.inState(a, DownloadEntryState.finished)]);
      expect(p.ends, hasLength(1));
      final last = p.ends.single!;
      expect(last.title, 'Dracula');
      expect(last.phase, LiveActivityPhase.finished);
      expect(p.showing, isFalse);
    });

    test('cancel ends at once, without a title', () async {
      final a = s.item('Dracula');
      await w.setQueue([a]);
      await w.setQueue(const []);
      expect(p.ends, [isNull]);
    });

    test('a failure ends it at once', () async {
      final a = s.item('Dracula');
      await w.setQueue([a]);
      await w.setQueue([s.inState(a, DownloadEntryState.needsAttention)]);
      expect(p.ends, [isNull]);
    });

    test('a finished one among a failed one ends at once', () async {
      final a = s.item('Dracula');
      final b = s.item('Emma', state: DownloadEntryState.queued);
      await w.setQueue([a, b]);
      await w.setQueue([
        s.inState(a, DownloadEntryState.finished),
        s.inState(b, DownloadEntryState.active),
      ]);
      await w.setQueue([
        s.inState(a, DownloadEntryState.finished),
        s.inState(b, DownloadEntryState.needsAttention),
      ]);
      expect(p.ends, [isNull]);
    });

    test(
      'removing a plugin cancels its downloads: the activity ends',
      () async {
        final a = s.item('Dracula', pluginId: 'gone');
        final b = s.item(
          'Emma',
          pluginId: 'gone',
          state: DownloadEntryState.queued,
        );
        await w.setQueue([a, b]);
        await w.setQueue(const []);
        expect(p.ends, [isNull]);
        expect(p.showing, isFalse);
      },
    );

    test('nothing is ended twice', () async {
      await w.setQueue([s.item('Dracula')]);
      await w.setQueue(const []);
      await w.setQueue(const []);
      expect(p.count('end'), 1);
    });
  });

  group('leftovers of a killed app', () {
    test('an empty queue at start ends them', () async {
      await w.setQueue(const []);
      expect(p.count('end'), 1);
      await w.setQueue(const []);
      expect(p.count('end'), 1, reason: 'only the first look');
      expect(p.count('start'), 0);
    });

    test('a download at start takes them over', () async {
      await w.setQueue([s.item('Dracula')]);
      expect(p.count('start'), 1);
      expect(p.count('end'), 0);
    });

    test('only paused downloads at start end them', () async {
      await w.setQueue([s.item('Dracula', state: DownloadEntryState.paused)]);
      expect(p.count('end'), 1);
      expect(p.count('start'), 0);
    });

    test('the switch off at start ends them', () async {
      w.progressOn = false;
      await w.setQueue([s.item('Dracula')]);
      expect(p.count('end'), 1);
      expect(p.count('start'), 0);
    });
  });

  group('channel', () {
    const channel = MethodChannel(liveActivityChannelName);
    final seen = <MethodCall>[];

    setUp(seen.clear);
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    void answer(Object? Function(MethodCall) handler) =>
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              seen.add(call);
              return handler(call);
            });

    test('the messages and their answers', () async {
      answer((call) {
        switch (call.method) {
          case 'availability':
            return 'disabled';
          case 'start':
            return true;
          case 'update':
            return 'dismissed';
        }
        return null;
      });
      final platform = ChannelLiveActivityPlatform();
      const state = LiveActivityState(
        title: 'Dracula',
        phase: LiveActivityPhase.downloading,
        bytesDone: 5,
        totalBytes: 10,
        secondsLeft: 60,
        queued: 1,
      );
      expect(await platform.availability(), LiveActivityAvailability.disabled);
      expect(await platform.start(state), isTrue);
      expect(await platform.update(state), LiveActivityUpdate.dismissed);
      await platform.end();
      await platform.end(state);
      expect(seen.map((c) => c.method), [
        'availability',
        'start',
        'update',
        'end',
        'end',
      ]);
      expect(seen[1].arguments, state.toChannel());
      expect(seen[3].arguments, isNull);
      expect(seen[4].arguments, {'state': state.toChannel()});
    });

    test('a failing or missing channel answers "nothing happened"', () async {
      final platform = ChannelLiveActivityPlatform();
      // No handler: MissingPluginException.
      expect(
        await platform.availability(),
        LiveActivityAvailability.unsupported,
      );
      expect(
        await platform.start(
          const LiveActivityState(
            title: 'x',
            phase: LiveActivityPhase.downloading,
          ),
        ),
        isFalse,
      );
      answer((_) => throw PlatformException(code: 'boom'));
      expect(
        await platform.update(
          const LiveActivityState(
            title: 'x',
            phase: LiveActivityPhase.downloading,
          ),
        ),
        LiveActivityUpdate.updated,
      );
      await platform.end();
    });
  });
}
