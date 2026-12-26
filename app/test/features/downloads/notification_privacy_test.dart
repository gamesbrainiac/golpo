// What a download may show outside the app (task 3.30 of
// add-search-and-downloads; spec "No private content on the lock screen" and
// "Notification actions are accessible").
//
// One table of hostile inputs is run through every Dart surface: the Android
// queue summary, the iOS Live Activity state (the maps that cross the
// platform channels) and every finished and needs-attention notification (as
// the platform receives it). Every text a surface shows must be clean, and
// none may hold a sentinel planted in a field that is not a title: an
// account name, a plugin message, an error code, a plugin or item id.
//
// Two guards make a new surface or field fail here until it is looked at:
// the keys of each channel map are listed, and every source file that
// builds a surface must use the one rule (`OutsideAppText`) and be named
// below. The Kotlin side is in `QueueNotificationTest.kt` and the Swift side
// in `app/ios/RunnerTests/LiveActivity` (`make test-ios-rules`).
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    as fln;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/download_notifier.dart';
import 'package:golpo/features/downloads/download_outcome_notifications.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/outside_app_text.dart';
import 'package:golpo/platform/downloads/android_progress_notification.dart';
import 'package:golpo/platform/downloads/live_activity_channel.dart';
import 'package:golpo/platform/notifications/flutter_local_notifier.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';

import '../../support/downloads_harness.dart';

/// Planted in every field that is not a title; it must never show.
const _sentinel = 'SENTINEL9b1f';

/// Titles an attacker or a careless publisher could choose.
final _hostileTitles = <String>[
  'Dracula',
  'Dracula\nline two\r\nline three\ttab',
  'Dracula\u202EEvil\u202C \u2066x\u2069 \u200Emark\u061C',
  'Bell\u0007 and \u0000 null and \u009F c1',
  'https://cdn.example/x.mp3?token=$_sentinel',
  'Dracula https://tb-cdn.st/dl/a/b.mp3?token=$_sentinel&expires=1',
  'www.example.com',
  'cdn.example.com/a/b',
  'tb-cdn.st',
  'host.example:8080',
  '192.168.1.5:8080',
  'listener@example.com',
  '/var/mobile/Containers/$_sentinel/part',
  '~/Library/$_sentinel',
  r'C:\Users\'
      '$_sentinel',
  'Dracula token=$_sentinel',
  'Dracula apikey=$_sentinel',
  '',
  '   \n\t  ',
  'Dracula and a very long title that goes on and on and on and on and on '
      'and on and on and on and on and on and on and on and on and on and on '
      'and on and on and on and on and on and on and on and on and on and on '
      'and on and on and on and on and on and on and on and on and on.',
  'a${'\u0301' * 4000}',
  'a' * 5000,
  'ab.' * 2000,
  '${'a-' * 3000}com',
];

/// Titles that only look odd and must stay.
const _plainTitles = <String, String>{
  'The key to Rebecca: a novel': 'The key to Rebecca: a novel',
  'AC/DC & me?': 'AC/DC & me?',
  'Mr.Hyde': 'Mr.Hyde',
  'Vol.2: The End': 'Vol.2: The End',
  'Les Misérables': 'Les Misérables',
  '日本語の本': '日本語の本',
};

final _unsafe = RegExp(
  r'[\u0000-\u001F\u007F-\u009F\u061C\u200E\u200F\u202A-\u202E\u2066-\u2069]',
);

/// Fails when [shown] (a text that leaves the app) is not clean.
void _expectClean(String shown, String where) {
  final reason =
      '$where: ${shown.length > 80 ? shown.substring(0, 80) : shown}';
  final lower = shown.toLowerCase();
  expect(lower, isNot(contains(_sentinel.toLowerCase())), reason: reason);
  for (final bad in ['example', 'cdn', '://', '@', '/var', '~/', 'www.']) {
    expect(lower, isNot(contains(bad)), reason: '$reason has "$bad"');
  }
  expect(shown, isNot(matches(_unsafe)), reason: reason);
  expect(shown.contains('\n'), isFalse, reason: reason);
  expect(shown, isNotEmpty, reason: reason);
  expect(shown.runes.length, lessThanOrEqualTo(400), reason: reason);
  expect(OutsideAppText.line(shown), shown, reason: '$reason is not clean');
}

/// The queue entry of a hostile [title] with a sentinel in every other field.
DownloadItem _hostileItem(
  DownloadsScenario s,
  String title, {
  DownloadEntryState state = DownloadEntryState.active,
  String? reason,
  String? fix,
}) => s.item(
  title,
  state: state,
  percent: 42,
  totalMb: 500,
  reason: reason,
  fix: fix,
  source:
      'LibriVox https://host.example/?key=$_sentinel $_sentinel@mail.example',
  message:
      'TorBox says: $_sentinel credits left 42, \$4.99 https://x.example/$_sentinel',
  errorCode: 'code-$_sentinel',
  pluginId: 'plugin-$_sentinel',
  itemId: 'item-$_sentinel',
);

void main() {
  late DownloadsScenario s;
  setUp(() => s = DownloadsScenario());

  group('the one rule', () {
    test('a hostile title is made clean, cut or replaced', () {
      for (final raw in _hostileTitles) {
        final shown = OutsideAppText.title(raw);
        _expectClean(shown, 'title ${raw.length}');
        expect(shown.runes.length, lessThanOrEqualTo(200));
        expect(OutsideAppText.title(shown), shown, reason: 'idempotent');
      }
    });

    test('a title that is only an address is the fixed word', () {
      for (final raw in _hostileTitles.where(
        (t) =>
            t.contains('.example') ||
            t.contains('tb-cdn') ||
            t.contains('192.'),
      )) {
        if (raw.startsWith('Dracula')) continue;
        expect(
          OutsideAppText.title(raw),
          OutsideAppText.fallbackTitle,
          reason: raw,
        );
      }
    });

    test('titles that only look odd stay as they are', () {
      _plainTitles.forEach((raw, want) {
        expect(OutsideAppText.title(raw), want);
      });
    });

    test('a plugin name loses its address and may end up empty', () {
      expect(
        OutsideAppText.name('LibriVox https://host.example/?key=$_sentinel'),
        'LibriVox',
      );
      expect(OutsideAppText.name('https://host.example'), isNull);
      expect(OutsideAppText.name(null), isNull);
    });
  });

  group('Android queue summary', () {
    test('every text of every state is clean, and only known keys cross', () {
      for (final raw in _hostileTitles) {
        for (final state in [
          DownloadEntryState.active,
          DownloadEntryState.paused,
        ]) {
          final items = [
            _hostileItem(s, raw, state: DownloadEntryState.active),
            _hostileItem(s, 'Next', state: DownloadEntryState.queued),
          ];
          final summary = buildQueueSummary(
            items,
            progressOn: true,
            timeLeft: (_) => const Duration(minutes: 12),
            pausedByNotification: state == DownloadEntryState.paused
                ? {items.first.id}
                : const {},
          );
          expect(summary, isNotNull);
          final map = summary!.toChannel();
          expect(map.keys.toSet(), {
            'progress',
            'title',
            'entryId',
            'percent',
            'text',
            'queued',
            'paused',
            'limited',
            'spoken',
          }, reason: 'a new field must be checked here and in Kotlin');
          for (final key in ['title', 'text', 'spoken']) {
            _expectClean(map[key]! as String, 'android $key of ${raw.length}');
          }
          expect(map['entryId'], items.first.id);
        }
      }
    });

    test('the switch off sends no title at all', () {
      final summary = buildQueueSummary([
        _hostileItem(s, 'Dracula'),
      ], progressOn: false)!;
      final map = summary.toChannel();
      expect(map['title'], '');
      expect(map['text'], '');
      expect(map['spoken'], '');
    });

    test('the content is one sentence with the progress in words', () {
      final summary = buildQueueSummary(
        [
          s.item('Dracula', totalMb: 500, percent: 42),
          s.item('Emma', state: DownloadEntryState.queued),
          s.item('Persuasion', state: DownloadEntryState.queued),
        ],
        progressOn: true,
        timeLeft: (_) => const Duration(minutes: 12),
      )!;
      expect(
        summary.spoken,
        'Downloading Dracula, 42 percent, 210 megabytes of 500 megabytes, '
        '12 minutes left, 2 queued',
      );
      expect(summary.spoken, isNot(contains('%')));
      expect(summary.spoken, isNot(contains(' MB')));
    });

    test('a paused summary says so in words', () {
      final item = s.item(
        'Dracula',
        totalMb: 500,
        percent: 42,
        state: DownloadEntryState.paused,
      );
      final summary = buildQueueSummary(
        [item],
        progressOn: true,
        pausedByNotification: {item.id},
      )!;
      expect(
        summary.spoken,
        startsWith(
          'Paused Dracula, 42 percent, 210 megabytes of 500 megabytes',
        ),
      );
    });
  });

  group('iOS Live Activity state', () {
    test('every title of every phase is clean, and only known keys cross', () {
      for (final raw in _hostileTitles) {
        for (final phase in LiveActivityPhase.values) {
          final state = LiveActivityState(
            title: raw,
            phase: phase,
            bytesDone: 5,
            totalBytes: 10,
            secondsLeft: 60,
            queued: 1,
            entryId: 'e1',
          );
          final map = state.toChannel();
          expect(map.keys.toSet(), {
            'title',
            'phase',
            'bytesDone',
            'totalBytes',
            'secondsLeft',
            'queued',
            // The opaque queue id the buttons act on (task 3.31), never drawn.
            'entryId',
          }, reason: 'a new field must be checked here and in Swift');
          _expectClean(map['title']! as String, 'live activity ${raw.length}');
        }
      }
    });

    test('the state built from the queue carries the clean title', () {
      final state = buildLiveActivityState([
        _hostileItem(s, 'Dracula\u202E https://cdn.example/x'),
      ])!;
      _expectClean(state.toChannel()['title']! as String, 'built state');
    });
  });

  group('finished and needs-attention notifications', () {
    Future<List<LocalNotification>> post(List<OutcomeNotification> all) async {
      final platform = FakeLocalNotifier();
      final notifier = LocalDownloadNotifier(
        notifier: platform,
        switches: DownloadNotificationSettings(_MemorySettings()),
        playbackSettings: InMemoryPlaybackSettingsStore(),
      );
      for (final n in all) {
        await notifier.post(
          n.type,
          id: n.id,
          title: n.title,
          body: n.body,
          actions: n.actions,
          payload: n.payload,
          groupKey: n.groupKey,
          groupSummary: n.groupSummary,
          silent: n.silent,
          lines: n.lines,
          category: n.category,
        );
      }
      return platform.shown;
    }

    final link = RegExp(
      r'^/(downloads|library/storage|player/[A-Za-z0-9_-]+|'
      r'plugins/[A-Za-z0-9_.-]+/(sign-in|settings))$',
    );

    void expectAllClean(List<LocalNotification> shown, String where) {
      expect(shown, isNotEmpty);
      for (final n in shown) {
        _expectClean(n.title, '$where title');
        _expectClean(n.body, '$where body');
        for (final l in n.lines) {
          _expectClean(l, '$where line');
        }
        for (final a in n.actions) {
          _expectClean(a.label, '$where button');
          _expectClean(a.spokenLabel ?? a.label, '$where spoken button');
          expect(a.id, matches(link), reason: '$where button id');
        }
        expect(
          n.payload,
          anyOf(isNull, matches(link)),
          reason: '$where payload',
        );
        expect(n.groupKey, anyOf(isNull, startsWith('golpo.')));
        expect(
          n.publicOnLockScreen,
          isTrue,
          reason: '$where: titles and counts only',
        );
        expect(n.channel.id, startsWith('download_'));
      }
    }

    test(
      'finished: a hostile title, a burst of them, and what is shown',
      () async {
        final burst = <String>[];
        final all = <OutcomeNotification>[];
        for (final raw in _hostileTitles) {
          final item = _hostileItem(s, raw, state: DownloadEntryState.finished);
          all.add(finishedNotificationFor(item)!);
          burst.add(OutsideAppText.title(raw));
        }
        all.add(finishedSummaryFor(burst));
        expectAllClean(await post(all), 'finished');
      },
    );

    test(
      'attention: one entry, several, a hostile plugin name and id',
      () async {
        final all = <OutcomeNotification>[];
        for (final raw in _hostileTitles) {
          final one = _hostileItem(
            s,
            raw,
            state: DownloadEntryState.needsAttention,
            reason: 'auth-required',
            fix: DownloadManager.signInFix,
          );
          all.add(attentionNotificationFor(attentionKeyOf(one), [one]));
        }
        for (final reason in [
          'auth-required',
          'storage-full',
          'plugin-settings-auth-required',
          'code-$_sentinel',
          null,
        ]) {
          final three = [
            for (final raw in _hostileTitles.take(3))
              _hostileItem(
                s,
                raw,
                state: DownloadEntryState.needsAttention,
                reason: reason,
              ),
          ];
          all.add(attentionNotificationFor(attentionKeyOf(three.first), three));
        }
        final shown = await post(all);
        expectAllClean(shown, 'attention');
        // The reason is Golpo's own sentence for the code, never the code, the
        // plugin's message or anything else the plugin said.
        for (final n in shown) {
          expect(n.body, isNot(contains('code-')));
          expect(n.body, isNot(contains('credits')));
          expect(n.body, isNot(contains(r'$4.99')));
        }
      },
    );

    test('a plugin name shows without its address', () async {
      final items = [
        for (final t in ['A', 'B', 'C'])
          _hostileItem(
            s,
            t,
            state: DownloadEntryState.needsAttention,
            reason: 'auth-required',
            fix: DownloadManager.signInFix,
          ),
      ];
      final n = attentionNotificationFor(attentionKeyOf(items.first), items);
      expect(n.title, '3 downloads from LibriVox need attention');
    });

    test(
      'the text of every download notification passes the notifier',
      () async {
        final platform = FakeLocalNotifier();
        final notifier = LocalDownloadNotifier(
          notifier: platform,
          switches: DownloadNotificationSettings(_MemorySettings()),
          playbackSettings: InMemoryPlaybackSettingsStore(),
        );
        // A caller that forgot the rule: the notifier still applies it.
        await notifier.post(
          DownloadNotificationType.finished,
          id: 1,
          title: 'Dracula\u202E https://cdn.example/x?token=$_sentinel',
          body: 'see /var/mobile/$_sentinel/x',
          lines: ['a@mail.example', 'ok'],
          actions: [
            const LocalNotificationAction(
              id: '/downloads',
              label: 'Open https://cdn.example',
              spokenLabel: 'Open cdn.example.com/x',
            ),
          ],
        );
        expectAllClean(platform.shown, 'forgetful caller');
      },
    );
  });

  group('lock screen and screen reader', () {
    test('Android shows each notification on the lock screen', () {
      const n = LocalNotification(
        id: 1,
        channel: downloadFinishedChannel,
        title: 'Dracula is ready',
        body: 'Downloaded to your library',
        publicOnLockScreen: true,
      );
      expect(androidDetailsOf(n).visibility, fln.NotificationVisibility.public);
      const other = LocalNotification(
        id: 2,
        channel: downloadFinishedChannel,
        title: 'x',
        body: 'y',
      );
      expect(androidDetailsOf(other).visibility, isNull);
    });

    test('the buttons name the title they act on', () {
      final finished = finishedNotificationFor(
        s.item('Dracula', state: DownloadEntryState.finished),
      )!;
      final play = finished.actions.single;
      expect(play.label, 'Play');
      expect(play.spokenLabel, 'Play Dracula');
      expect(androidActionOf(play).title, 'Play Dracula');

      final item = s.item(
        'Dracula',
        state: DownloadEntryState.needsAttention,
        reason: 'auth-required',
        fix: DownloadManager.signInFix,
      );
      final attention = attentionNotificationFor(attentionKeyOf(item), [item]);
      final signIn = attention.actions.single;
      expect(signIn.label, 'Sign in');
      expect(signIn.spokenLabel, 'Sign in to continue Dracula');
      expect(androidActionOf(signIn).title, 'Sign in to continue Dracula');
    });

    test('a long title is cut inside a button', () {
      final item = s.item(
        'The Adventures of Sherlock Holmes',
        state: DownloadEntryState.finished,
      );
      final play = finishedNotificationFor(item)!.actions.single;
      expect(play.spokenLabel, 'Play The Adventures of Sherl…');
    });

    test('a button of several entries names no single title', () {
      final items = [
        for (final t in ['A', 'B'])
          s.item(
            t,
            state: DownloadEntryState.needsAttention,
            reason: 'auth-required',
            fix: DownloadManager.signInFix,
          ),
      ];
      final n = attentionNotificationFor(attentionKeyOf(items.first), items);
      expect(n.actions.single.spokenLabel, isNull);
    });
  });

  group('every surface passes the one rule', () {
    // The files that build something shown outside the app. A new one fails
    // here: add it, use OutsideAppText in it and cover it above.
    const surfaces = {
      'lib/features/downloads/download_notifier.dart',
      'lib/features/downloads/download_outcome_notifications.dart',
      'lib/platform/downloads/android_progress_notification.dart',
      'lib/platform/downloads/live_activity_channel.dart',
    };
    final builds = RegExp(
      r'\b(LocalNotification|LiveActivityState|AndroidQueueSummary|'
      r'OutcomeNotification)\(|\.post\(\s*(\w+\.)?(type|DownloadNotificationType)',
    );

    test('the files that build one are known and use the rule', () {
      final found = <String>{};
      for (final f in Directory('lib').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        if (f.path.endsWith('outside_app_text.dart')) continue;
        final source = f.readAsStringSync();
        final code = source.replaceAll(
          RegExp(r'^\s*//.*$', multiLine: true),
          '',
        );
        if (builds.hasMatch(code)) found.add(f.path);
      }
      final unknown = found.difference(surfaces);
      expect(
        unknown.difference(_otherNotifications),
        isEmpty,
        reason:
            'a new surface: route its texts through OutsideAppText, '
            'test it here, then list it in this test',
      );
      for (final f in surfaces) {
        expect(
          File(f).readAsStringSync(),
          contains('OutsideAppText'),
          reason: f,
        );
      }
    });
  });
}

/// Files that build a `LocalNotification` of another feature (not a download
/// surface); the privacy rule is about downloads.
const _otherNotifications = <String>{};

/// A settings store in memory.
final class _MemorySettings implements SettingsStore {
  final Map<String, String> values = {};

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<void> setString(String key, String value) async => values[key] = value;

  @override
  Future<int?> getInt(String key) async => int.tryParse(values[key] ?? '');

  @override
  Future<void> setInt(String key, int value) => setString(key, '$value');

  @override
  Future<bool?> getBool(String key) async =>
      values[key] == null ? null : values[key] == 'true';

  @override
  Future<void> setBool(String key, bool value) => setString(key, '$value');

  @override
  Future<double?> getDouble(String key) async =>
      double.tryParse(values[key] ?? '');

  @override
  Future<void> setDouble(String key, double value) => setString(key, '$value');

  @override
  Future<void> remove(String key) async => values.remove(key);

  @override
  Future<Map<String, String>> readAll() async => Map.of(values);

  @override
  Stream<String?> watchString(String key) => Stream.value(values[key]);
}
