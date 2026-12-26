@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/downloads/live_activity_channel.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../support/downloads_harness.dart';
import '../../support/live_activity_harness.dart';

// Task 3.31 of add-search-and-downloads: the buttons of the iOS Live Activity
// reach the queue through the bridge, for the entry that was drawn and no
// other. The Swift rules (which buttons, which iOS version) are checked by
// `make test-ios-rules`.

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

  LiveActivityCommand cmd(LiveActivityCommandKind k, String id) =>
      LiveActivityCommand(k, id);

  group('reading a press', () {
    test('a well-formed press is read', () {
      expect(
        LiveActivityCommand.fromChannel({
          'command': 'pause',
          'entryId': 'e-1_A',
        }),
        const LiveActivityCommand(LiveActivityCommandKind.pause, 'e-1_A'),
      );
      expect(
        LiveActivityCommand.fromChannel({'command': 'openDownloads'}),
        const LiveActivityCommand(LiveActivityCommandKind.openDownloads),
      );
    });

    test('anything else is refused', () {
      for (final raw in <Object?>[
        null,
        'pause',
        {'command': 'cancel', 'entryId': 'e1'},
        {'command': 'pause'},
        {'command': 'pause', 'entryId': ''},
        {'command': 'pause', 'entryId': '../x'},
        {'command': 'play', 'entryId': 'a/b'},
        {'command': 'play', 'entryId': 'a' * 65},
        {'command': 'resume', 'entryId': 5},
      ]) {
        expect(LiveActivityCommand.fromChannel(raw), isNull, reason: '$raw');
      }
    });

    test(
      'the channel answers takeCommands and forwards later presses',
      () async {
        final calls = <String>[];
        const channel = MethodChannel('test/live_activity_commands');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              calls.add(call.method);
              return [
                {'command': 'pause', 'entryId': 'e1'},
                {'command': 'bogus'},
              ];
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null),
        );
        final platform = ChannelLiveActivityPlatform(channel: channel);
        expect(await platform.takePendingCommands(), [
          const LiveActivityCommand(LiveActivityCommandKind.pause, 'e1'),
        ]);
        expect(calls, ['takeCommands']);

        final later = <LiveActivityCommand>[];
        platform.commands.listen(later.add);
        for (final args in <Object?>[
          {'command': 'play', 'entryId': 'e2'},
          {'command': 'play', 'entryId': 'bad id'},
        ]) {
          await TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .handlePlatformMessage(
                channel.name,
                channel.codec.encodeMethodCall(MethodCall('command', args)),
                (_) {},
              );
        }
        await Future<void>.delayed(Duration.zero);
        expect(later, [
          const LiveActivityCommand(LiveActivityCommandKind.play, 'e2'),
        ]);
      },
    );
  });

  group('Pause and Resume', () {
    test(
      'Pause pauses the entry that was shown, not the current one',
      () async {
        final shown = s.item('Dracula');
        final other = s.item('Emma');
        await w.setQueue([shown, other]);
        p.press(cmd(LiveActivityCommandKind.pause, other.id));
        await w.settle();
        expect(s.controller.calls, contains('pause:${other.id}'));
        expect(s.controller.calls, isNot(contains('pause:${shown.id}')));
      },
    );

    test('Pause of an entry that has since finished does nothing', () async {
      final done = s.item('Dracula', state: DownloadEntryState.finished);
      await w.setQueue([done, s.item('Emma')]);
      p.press(cmd(LiveActivityCommandKind.pause, done.id));
      await w.settle();
      expect(s.controller.calls.where((c) => c.startsWith('pause')), isEmpty);
    });

    test('Resume resumes a paused entry only', () async {
      final paused = s.item('Dracula', state: DownloadEntryState.paused);
      final active = s.item('Emma');
      await w.setQueue([paused, active]);
      p.press(cmd(LiveActivityCommandKind.resume, active.id));
      p.press(cmd(LiveActivityCommandKind.resume, paused.id));
      await w.settle();
      expect(s.controller.calls.where((c) => c.startsWith('resume')), [
        'resume:${paused.id}',
      ]);
    });

    test(
      'an unknown entry, a text entry and a made-up id do nothing',
      () async {
        final text = s.item('Notes', kind: DownloadKind.text);
        await w.setQueue([s.item('Dracula'), text]);
        p.press(cmd(LiveActivityCommandKind.pause, 'nope'));
        p.press(cmd(LiveActivityCommandKind.pause, text.id));
        await w.settle();
        expect(s.controller.calls.where((c) => c.startsWith('pause')), isEmpty);
      },
    );
  });

  group('Cancel', () {
    test('only asks; cancels when the user confirms', () async {
      final item = s.item('Dracula');
      await w.setQueue([item]);
      w.cancelConfirmed = false;
      p.press(cmd(LiveActivityCommandKind.confirmCancel, item.id));
      await w.settle();
      expect(w.cancelAsked, ['Dracula']);
      expect(s.controller.calls.where((c) => c.startsWith('cancel')), isEmpty);

      w.cancelConfirmed = true;
      p.press(cmd(LiveActivityCommandKind.confirmCancel, item.id));
      await w.settle();
      expect(w.cancelAsked, ['Dracula', 'Dracula']);
      expect(s.controller.cancelledId, item.id);
    });

    test('asks about the entry that was shown, by its title', () async {
      final shown = s.item('Dracula');
      final other = s.item('Emma');
      await w.setQueue([shown, other]);
      w.cancelConfirmed = true;
      p.press(cmd(LiveActivityCommandKind.confirmCancel, other.id));
      await w.settle();
      expect(w.cancelAsked, ['Emma']);
      expect(s.controller.cancelledId, other.id);
    });

    test('a finished entry is not asked about', () async {
      final done = s.item('Dracula', state: DownloadEntryState.finished);
      await w.setQueue([done, s.item('Emma')]);
      p.press(cmd(LiveActivityCommandKind.confirmCancel, done.id));
      await w.settle();
      expect(w.cancelAsked, isEmpty);
    });
  });

  group('Play and the tap', () {
    test('Play plays the book of the finished entry', () async {
      final done = s.item('Dracula', state: DownloadEntryState.finished);
      await w.setQueue([done]);
      p.press(cmd(LiveActivityCommandKind.play, done.id));
      await w.settle();
      expect(w.played, [done.entry.bookId]);
    });

    test('Play for an entry that is not finished does nothing', () async {
      final active = s.item('Dracula');
      await w.setQueue([active]);
      p.press(cmd(LiveActivityCommandKind.play, active.id));
      await w.settle();
      expect(w.played, isEmpty);
    });

    test('a tap on the activity opens the Downloads tab', () async {
      await w.setQueue([s.item('Dracula')]);
      p.press(const LiveActivityCommand(LiveActivityCommandKind.openDownloads));
      await w.settle();
      expect(w.downloadsOpened, 1);
    });
  });

  group('presses from before the app listened', () {
    test('run once the queue is known, oldest first', () async {
      final a = s.item('Dracula');
      final b = s.item('Emma');
      p.pendingCommands.addAll([
        cmd(LiveActivityCommandKind.pause, a.id),
        cmd(LiveActivityCommandKind.pause, b.id),
      ]);
      await w.setQueue([a, b]);
      await w.settle();
      expect(s.controller.calls.where((c) => c.startsWith('pause')), [
        'pause:${a.id}',
        'pause:${b.id}',
      ]);
      expect(p.pendingCommands, isEmpty);
    });
  });

  group('the state', () {
    test('carries the id of the entry it shows', () {
      final item = s.item('Dracula');
      expect(buildLiveActivityState([item])!.entryId, item.id);
      expect(buildLiveActivityState([item])!.toChannel()['entryId'], item.id);
    });

    test('an id that is not well formed is not sent', () {
      const state = LiveActivityState(
        title: 'Dracula',
        phase: LiveActivityPhase.downloading,
        entryId: 'a b/../c',
      );
      expect(state.toChannel()['entryId'], isNull);
    });

    test('the finished state names the finished entry', () async {
      final item = s.item('Dracula');
      await w.setQueue([item]);
      await w.setQueue([s.inState(item, DownloadEntryState.finished)]);
      expect(p.ends.single?.phase, LiveActivityPhase.finished);
      expect(p.ends.single?.entryId, item.id);
    });
  });
}
