// Finished and needs-attention notifications (task 3.29 of
// add-search-and-downloads): what each says and links to, grouping and
// per-plugin coalescing on a fake clock, the switches, a refused
// permission and the foreground, text entries, each action's routing in the
// real app (a removed book and hostile payloads included), and that no
// link, host, token, key, path or plugin message ever reaches a
// notification.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/downloads/download_notifier.dart';
import 'package:golpo/features/downloads/download_outcome_notifications.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_policy.dart';
import 'package:golpo/features/downloads/notification_routing.dart';
import 'package:golpo/features/library/library_storage_screen.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/platform/notifications/flutter_local_notifier.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:golpo_plugin_host/testing.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/downloads_harness.dart';
import '../../support/library_harness.dart';
import '../../support/notification_harness.dart';
import '../../support/outcome_notification_harness.dart';
import '../../support/player_harness.dart';
import '../../support/plugin_ui_harness.dart';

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

/// A local notifier whose show always fails.
final class _BrokenNotifier implements LocalNotifier {
  final FakeLocalNotifier inner = FakeLocalNotifier();

  @override
  Future<void> ensureChannel(LocalNotificationChannel channel) async {}

  @override
  Future<NotificationPermissionStatus> permissionStatus() async =>
      NotificationPermissionStatus.granted;

  @override
  Future<NotificationPermissionStatus> requestPermission() async =>
      NotificationPermissionStatus.granted;

  @override
  Future<void> show(LocalNotification notification) =>
      Future.error(StateError('no platform'));

  @override
  Future<void> cancel(int id) => Future.error(StateError('no platform'));

  @override
  Stream<LocalNotificationTap> get taps => inner.taps;

  @override
  Future<LocalNotificationTap?> launchTap() async => null;
}

/// The watcher alone over the real notifier, a fake platform and a fake
/// clock.
final class _Rig {
  _Rig({LocalNotifier? platform}) : platform = platform ?? FakeLocalNotifier() {
    switches = DownloadNotificationSettings(settings);
    watcher = DownloadOutcomeNotifications(
      controller: controller,
      notifier: LocalDownloadNotifier(
        notifier: this.platform,
        switches: switches,
        playbackSettings: InMemoryPlaybackSettingsStore(),
      ),
      clock: clock,
      inForeground: () => foreground,
      taps: this.platform.taps,
    );
  }

  final LocalNotifier platform;
  final controller = FakeDownloadsController();
  final clock = FakeClock();
  final settings = _MemorySettings();
  late final DownloadNotificationSettings switches;
  late final DownloadOutcomeNotifications watcher;
  bool foreground = false;
  int _n = 0;

  FakeLocalNotifier get fake => platform as FakeLocalNotifier;

  List<LocalNotification> get active => fake.active.values.toList();

  DownloadItem item(
    String title, {
    String? id,
    String pluginId = 'librivox',
    String source = 'LibriVox',
    DownloadEntryState state = DownloadEntryState.active,
    DownloadKind kind = DownloadKind.audiobook,
    String? reason,
    String? fix,
  }) {
    final n = _n++;
    return DownloadItem(
      entry: DownloadEntry(
        id: id ?? 'e$n',
        kind: kind,
        bookId: 'b-${id ?? 'e$n'}',
        pluginId: pluginId,
        itemId: 'i$n',
        title: title,
        state: state,
        stateReason: reason,
        attentionFix: fix,
        queueOrder: n,
        cellularOnce: false,
        enqueuedAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
      bytesDone: 0,
      totalBytes: 1,
      sampledAt: clock.now(),
      sourceName: source,
    );
  }

  DownloadItem to(
    DownloadItem base,
    DownloadEntryState state, {
    String? reason,
    String? fix,
  }) {
    final e = base.entry;
    return DownloadItem(
      entry: DownloadEntry(
        id: e.id,
        kind: e.kind,
        bookId: e.bookId,
        pluginId: e.pluginId,
        itemId: e.itemId,
        title: e.title,
        state: state,
        stateReason: reason,
        attentionFix: fix,
        queueOrder: e.queueOrder,
        cellularOnce: false,
        enqueuedAt: e.enqueuedAt,
        updatedAt: e.updatedAt,
      ),
      bytesDone: 0,
      totalBytes: 1,
      sampledAt: clock.now(),
      sourceName: base.sourceName,
    );
  }

  DownloadItem signInFailed(DownloadItem base) => to(
    base,
    DownloadEntryState.needsAttention,
    reason: 'auth-required',
    fix: DownloadManager.signInFix,
  );

  Future<void> start([List<DownloadItem> initial = const []]) async {
    controller.set(initial);
    watcher.start();
    await watcher.settled;
  }

  Future<void> set(List<DownloadItem> items) async {
    controller.set(items);
    // Each step is chained; wait until the chain is idle.
    for (var i = 0; i < 3; i++) {
      await Future<void>.delayed(Duration.zero);
      await watcher.settled;
    }
  }
}

String _where(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(Navigator).first))
        .routerDelegate
        .currentConfiguration
        .uri
        .toString();

void main() {
  group('content', () {
    final rig = _Rig();

    test('finished: "Dracula is ready" with Play linking to the book', () {
      final n = finishedNotificationFor(
        rig.item('Dracula', id: 'x1', state: DownloadEntryState.finished),
      )!;
      expect(n.type, DownloadNotificationType.finished);
      expect(n.title, 'Dracula is ready');
      expect(n.body, 'Downloaded to your library');
      expect(n.payload, '/player/b-x1');
      expect(n.actions.single.label, 'Play');
      expect(n.actions.single.id, '/player/b-x1');
      expect(n.groupKey, finishedNotificationGroup);
      expect(n.category, iosPlayCategory);
      expect(n.silent, isFalse);
      expect(n.id, finishedNotificationId('b-x1'));
    });

    test('a book id that is not a plain id gets no Play button', () {
      final base = rig.item('Dracula', state: DownloadEntryState.finished);
      final odd = DownloadItem(
        entry: DownloadEntry(
          id: base.entry.id,
          kind: DownloadKind.audiobook,
          bookId: '../etc',
          pluginId: 'librivox',
          itemId: 'i',
          title: 'Dracula',
          state: DownloadEntryState.finished,
          queueOrder: 0,
          cellularOnce: false,
          enqueuedAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
        bytesDone: 0,
        totalBytes: 1,
        sampledAt: DateTime.utc(2026),
      );
      final n = finishedNotificationFor(odd)!;
      expect(n.actions, isEmpty);
      expect(n.payload, downloadsNotificationLink);
      expect(n.category, isNull);
    });

    test('text entries have no finished notification', () {
      expect(
        finishedNotificationFor(
          rig.item(
            'Dracula',
            kind: DownloadKind.text,
            state: DownloadEntryState.finished,
          ),
        ),
        isNull,
      );
    });

    test('the summary counts and lists the titles, cut after five', () {
      final five = finishedSummaryFor(['A', 'B', 'C', 'D', 'E']);
      expect(five.title, '5 audiobooks are ready');
      expect(five.lines, ['A', 'B', 'C', 'D', 'E']);
      expect(five.groupSummary, isTrue);
      expect(five.silent, isTrue);
      expect(five.payload, downloadsNotificationLink);
      expect(five.id, finishedSummaryNotificationId);
      final seven = finishedSummaryFor(['A', 'B', 'C', 'D', 'E', 'F', 'G']);
      expect(seven.title, '7 audiobooks are ready');
      expect(seven.lines, ['A', 'B', 'C', 'D', 'and 3 more']);
      expect(seven.lines, hasLength(DownloadsPolicy.maxNotificationLines));
    });

    DownloadItem failed(
      String title, {
      String? reason,
      String? fix,
      String pluginId = 'librivox',
      String source = 'LibriVox',
    }) => rig.to(
      rig.item(title, pluginId: pluginId, source: source),
      DownloadEntryState.needsAttention,
      reason: reason,
      fix: fix,
    );

    test('attention: one entry states the reason, one Sign in button', () {
      final item = failed(
        'Dracula',
        reason: 'auth-required',
        fix: DownloadManager.signInFix,
      );
      final n = attentionNotificationFor(attentionKeyOf(item), [item]);
      expect(n.type, DownloadNotificationType.attention);
      expect(n.title, 'Dracula needs attention');
      expect(n.body, 'Sign in to the source to continue.');
      expect(n.payload, '/downloads');
      expect(n.actions.single.label, 'Sign in');
      expect(n.actions.single.id, '/plugins/librivox/sign-in');
      expect(n.lines, isEmpty);
    });

    test('attention: three entries are one notification with a count', () {
      final items = [
        for (final t in ['A', 'B', 'C'])
          failed(t, reason: 'auth-required', fix: DownloadManager.signInFix),
      ];
      final n = attentionNotificationFor(attentionKeyOf(items.first), items);
      expect(n.title, '3 downloads from LibriVox need attention');
      expect(n.body, 'Sign in to the source to continue.');
      expect(n.lines, ['A', 'B', 'C']);
      expect(n.actions, hasLength(1));
    });

    test('attention: different reasons get the fixed mixed sentence', () {
      final items = [
        failed('A', reason: 'server-error', fix: DownloadManager.retryFix),
        failed('B', reason: 'not-found', fix: DownloadManager.retryFix),
      ];
      final n = attentionNotificationFor(attentionKeyOf(items.first), items);
      expect(n.body, DownloadOutcomeText.mixedReasons);
      expect(n.actions.single.label, 'Open Downloads');
      expect(n.actions.single.id, '/downloads');
    });

    test('each fix links to the destination of its Downloads row button', () {
      final cases = <(DownloadItem, String, String)>[
        (
          failed('A', reason: 'low-storage'),
          'Manage storage',
          '/library/storage',
        ),
        (
          failed('A', reason: 'storage-full', fix: DownloadManager.retryFix),
          'Manage storage',
          '/library/storage',
        ),
        (
          failed(
            'A',
            reason: 'plugin-settings-auth-required',
            fix: PluginSettingsAttentionFix.settingsOnly,
          ),
          'Plugin settings',
          '/plugins/librivox/settings',
        ),
        (
          failed(
            'A',
            reason: 'plugin-settings-network',
            fix: PluginSettingsAttentionFix.retryAndSettings,
          ),
          'Plugin settings',
          '/plugins/librivox/settings',
        ),
        (
          failed('A', reason: 'network', fix: DownloadManager.retryFix),
          'Open Downloads',
          '/downloads',
        ),
        (failed('A', reason: 'not-entitled'), 'Open Downloads', '/downloads'),
        (
          failed(
            'A',
            reason: 'auth-required',
            fix: DownloadManager.signInFix,
            pluginId: 'bad id/x',
          ),
          'Open Downloads',
          '/downloads',
        ),
      ];
      for (final (item, label, link) in cases) {
        final n = attentionNotificationFor(attentionKeyOf(item), [item]);
        expect(n.actions.single.label, label, reason: item.entry.stateReason);
        expect(n.actions.single.id, link, reason: item.entry.stateReason);
        expect(parseNotificationLink(n.actions.single.id), isNotNull);
        expect(parseNotificationLink(n.payload), isA<OpenDownloadsLink>());
      }
    });

    test('an unknown code gets the generic sentence, never the code', () {
      final item = failed('A', reason: 'weird-code-from-somewhere');
      final n = attentionNotificationFor(attentionKeyOf(item), [item]);
      expect(n.body, 'Something went wrong with this download. Try again.');
      expect(n.texts.join(' '), isNot(contains('weird-code')));
    });

    test('plugin names and titles are plain and cut like the rows', () {
      final long = 'L' * 500;
      final items = [
        for (final t in ['A\u202Eb', 'B\nc'])
          failed(
            t,
            reason: 'auth-required',
            fix: DownloadManager.signInFix,
            source: '$long\u202E',
          ),
      ];
      final n = attentionNotificationFor(attentionKeyOf(items.first), items);
      expect(n.lines, ['Ab', 'B c']);
      expect(n.title, contains('…'));
      expect(n.title.length, lessThan(DownloadsPolicy.maxTextChars + 40));
      expect(n.title, isNot(contains('\u202E')));
    });

    test('ids are stable, apart, and clear of the other notifications', () {
      expect(finishedNotificationId('b1'), finishedNotificationId('b1'));
      expect(finishedNotificationId('b1'), isNot(finishedNotificationId('b2')));
      final ids = {
        for (var i = 0; i < 200; i++) ...[
          finishedNotificationId('book-$i'),
          attentionNotificationId('plugin-$i', 'signIn'),
        ],
      };
      for (final id in ids) {
        expect(id, inInclusiveRange(1100000000, 1299999999));
      }
      for (final taken in [3160, 3161, finishedSummaryNotificationId, 4090]) {
        expect(ids, isNot(contains(taken)));
      }
      expect(
        attentionNotificationId('p', 'signIn'),
        isNot(attentionNotificationId('p', 'manageStorage')),
      );
    });

    test('the two new link shapes parse, look-alikes do not', () {
      expect(
        parseNotificationLink('/library/storage'),
        isA<ManageStorageLink>(),
      );
      final settings = parseNotificationLink('/plugins/org.a-b_c/settings');
      expect((settings! as PluginSettingsLink).pluginId, 'org.a-b_c');
      for (final bad in [
        '/library/storage/',
        '/library/storage?x=1',
        '/library',
        '/plugins/../settings',
        '/plugins/a/settings/x',
        '/plugins//settings',
        '/plugins/a%2Fb/settings',
        'https://x.example/library/storage',
      ]) {
        expect(parseNotificationLink(bad), isNull, reason: bad);
      }
    });
  });

  group('no secret reaches a notification', () {
    const link =
        'https://api.torbox.app/v1/api/torrents/requestdl'
        '?token=$leakKeyA&key=${'TEST KEY/b+c=9&x?y'}&file_id=3';
    const path = '/data/user/0/me.nafiulis.golpo/files/Downloads/e1/a.mp3';
    final scan = SecretScan(const [leakKeyA, leakKeyB, link, path]);

    List<DownloadItem> poisoned(_Rig rig) {
      DownloadItem one(String title, String id, String reason, String? fix) {
        final base = rig.item(title, id: id);
        final e = base.entry;
        return DownloadItem(
          entry: DownloadEntry(
            id: e.id,
            kind: e.kind,
            bookId: e.bookId,
            pluginId: e.pluginId,
            itemId: link,
            title: title,
            state: DownloadEntryState.needsAttention,
            stateReason: reason,
            attentionFix: fix,
            metadataJson: '{"url":"$link","path":"$path"}',
            queueOrder: e.queueOrder,
            cellularOnce: false,
            enqueuedAt: e.enqueuedAt,
            updatedAt: e.updatedAt,
          ),
          bytesDone: 0,
          totalBytes: 1,
          sampledAt: rig.clock.now(),
          sourceName: 'TorBox',
          errorCode: 'Failed: $link at $path',
          pluginMessage: 'TorBox says: $link key=$leakKeyB file $path',
        );
      }

      return [
        one('Dracula', 'p1', link, null),
        one('Emma', 'p2', 'auth-required', DownloadManager.signInFix),
        one(
          'Persuasion',
          'p3',
          'Error: $leakKeyA $path',
          DownloadManager.retryFix,
        ),
        one(
          'Ivanhoe',
          'p4',
          'plugin-settings-not-entitled',
          PluginSettingsAttentionFix.settingsOnly,
        ),
      ];
    }

    void expectClean(Iterable<String> texts) {
      for (final text in texts) {
        expect(scan.findInText(text), isEmpty, reason: text);
        for (final bit in ['http', 'torbox.app', 'token', '/data/', 'a.mp3']) {
          expect(text.toLowerCase(), isNot(contains(bit)), reason: text);
        }
      }
    }

    test('content built from tokened links, keys and paths holds none', () {
      final rig = _Rig();
      final items = poisoned(rig);
      for (final item in items) {
        expectClean(
          attentionNotificationFor(attentionKeyOf(item), [item]).texts,
        );
        expectClean(finishedNotificationFor(item)!.texts);
      }
      expectClean(
        attentionNotificationFor(attentionKeyOf(items[0]), items).texts,
      );
      expectClean(finishedSummaryFor(['Dracula', 'Emma']).texts);
    });

    test('nor does anything the watcher posts or cancels', () async {
      final rig = _Rig();
      final items = poisoned(rig);
      final active = [
        for (final i in items) rig.to(i, DownloadEntryState.active),
      ];
      await rig.start(active);
      await rig.set(items);
      await rig.set([
        for (final i in items) rig.to(i, DownloadEntryState.finished),
      ]);
      expect(rig.fake.shown, isNotEmpty);
      expectClean([
        for (final n in rig.fake.shown) ...[
          n.title,
          n.body,
          ?n.payload,
          ...n.lines,
          ?n.groupKey,
          ?n.category,
          for (final a in n.actions) ...[a.id, a.label],
        ],
      ]);
    });
  });

  group('finished grouping on the clock', () {
    test('what was finished at launch is not announced', () async {
      final rig = _Rig();
      await rig.start([
        rig.item('Old', state: DownloadEntryState.finished),
        rig.signInFailed(rig.item('Failed before')),
      ]);
      await rig.set(rig.controller.current);
      expect(rig.fake.shown, isEmpty);
    });

    test(
      'five in a few minutes: one summary, only the first has sound',
      () async {
        final rig = _Rig();
        final titles = ['A', 'B', 'C', 'D', 'E'];
        final items = [for (final t in titles) rig.item(t, id: t)];
        await rig.start(items);
        var queue = items;
        for (var i = 0; i < titles.length; i++) {
          queue = [
            for (final (j, q) in queue.indexed)
              j == i ? rig.to(q, DownloadEntryState.finished) : q,
          ];
          await rig.set(queue);
          rig.clock.advance(const Duration(minutes: 1));
        }
        final children = [
          for (final n in rig.fake.shown)
            if (!n.groupSummary) n,
        ];
        expect(children.map((n) => n.title), [
          for (final t in titles) '$t is ready',
        ]);
        expect(children.first.silent, isFalse);
        expect(children.skip(1).every((n) => n.silent), isTrue);
        expect(
          children.every((n) => n.groupKey == finishedNotificationGroup),
          isTrue,
        );
        final summary = rig.fake.active[finishedSummaryNotificationId]!;
        expect(summary.title, '5 audiobooks are ready');
        expect(summary.lines, titles);
        expect(summary.silent, isTrue);
        expect(summary.groupSummary, isTrue);
        expect(summary.channel.id, downloadFinishedChannel.id);
        expect(rig.active, hasLength(6));
      },
    );

    test('a finish after the quiet window starts a new burst', () async {
      final rig = _Rig();
      final a = rig.item('A', id: 'A');
      final b = rig.item('B', id: 'B');
      final c = rig.item('C', id: 'C');
      await rig.start([a, b, c]);
      await rig.set([rig.to(a, DownloadEntryState.finished), b, c]);
      rig.clock.advance(const Duration(minutes: 2));
      await rig.set([
        rig.to(a, DownloadEntryState.finished),
        rig.to(b, DownloadEntryState.finished),
        c,
      ]);
      expect(
        rig.fake.active[finishedSummaryNotificationId]?.title,
        '2 audiobooks are ready',
      );
      rig.clock.advance(
        DownloadsPolicy.finishedBurstWindow + const Duration(seconds: 1),
      );
      await rig.set([
        for (final i in [a, b, c]) rig.to(i, DownloadEntryState.finished),
      ]);
      expect(rig.fake.active[finishedSummaryNotificationId], isNull);
      final last = rig.fake.shown.last;
      expect(last.title, 'C is ready');
      expect(last.silent, isFalse);
      expect(rig.watcher.burstBookIds, ['b-C']);
    });

    test('Play on one dismisses it and recounts the summary', () async {
      final rig = _Rig();
      final items = [
        for (final t in ['A', 'B', 'C']) rig.item(t, id: t),
      ];
      await rig.start(items);
      await rig.set([
        for (final i in items) rig.to(i, DownloadEntryState.finished),
      ]);
      expect(
        rig.fake.active[finishedSummaryNotificationId]?.title,
        '3 audiobooks are ready',
      );
      rig.fake.tap(actionId: '/player/b-A', payload: '/player/b-A');
      await rig.set(rig.controller.current);
      expect(
        rig.fake.active.containsKey(finishedNotificationId('b-A')),
        isFalse,
      );
      expect(
        rig.fake.active[finishedSummaryNotificationId]?.title,
        '2 audiobooks are ready',
      );
      // iOS: the declared button's fixed id, the book in the payload.
      rig.fake.tap(actionId: iosPlayActionId, payload: '/player/b-B');
      await rig.set(rig.controller.current);
      expect(
        rig.fake.active.containsKey(finishedNotificationId('b-B')),
        isFalse,
      );
      expect(rig.fake.active[finishedSummaryNotificationId], isNull);
    });

    test('nothing new is posted while the app is in the foreground', () async {
      final rig = _Rig()..foreground = true;
      final a = rig.item('A');
      final b = rig.item('B');
      await rig.start([a, b]);
      await rig.set([
        rig.to(a, DownloadEntryState.finished),
        rig.signInFailed(b),
      ]);
      expect(rig.fake.shown, isEmpty);
      // Going to the background later does not announce the old news.
      rig.foreground = false;
      await rig.set(rig.controller.current);
      expect(rig.fake.shown, isEmpty);
    });
  });

  group('attention coalescing on the clock', () {
    test(
      'three sign-ins of one plugin: one notification, one button',
      () async {
        final rig = _Rig();
        final items = [
          for (final t in ['A', 'B', 'C']) rig.item(t, id: t),
        ];
        await rig.start(items);
        var queue = items;
        for (var i = 0; i < 3; i++) {
          queue = [
            for (final (j, q) in queue.indexed)
              j == i ? rig.signInFailed(q) : q,
          ];
          await rig.set(queue);
          rig.clock.advance(const Duration(seconds: 30));
        }
        final id = attentionNotificationId('librivox', 'signIn');
        expect(rig.active, hasLength(1));
        final n = rig.fake.active[id]!;
        expect(n.title, '3 downloads from LibriVox need attention');
        expect(n.actions.single.label, 'Sign in');
        expect(n.channel.id, downloadAttentionChannel.id);
        final posts = rig.fake.shown.where((s) => s.id == id).toList();
        expect(posts.map((p) => p.silent), [false, true, true]);
      },
    );

    test('after the quiet window a new entry alerts again', () async {
      final rig = _Rig();
      final a = rig.item('A');
      final b = rig.item('B');
      await rig.start([a, b]);
      await rig.set([rig.signInFailed(a), b]);
      rig.clock.advance(
        DownloadsPolicy.attentionQuietWindow + const Duration(seconds: 1),
      );
      await rig.set([rig.signInFailed(a), rig.signInFailed(b)]);
      expect(rig.fake.shown.map((s) => s.silent), [false, false]);
    });

    test('each plugin and each fix is its own notification', () async {
      final rig = _Rig();
      final a = rig.item('A');
      final b = rig.item('B', pluginId: 'mock-store', source: 'Mock Store');
      final c = rig.item('C');
      await rig.start([a, b, c]);
      await rig.set([
        rig.signInFailed(a),
        rig.signInFailed(b),
        rig.to(c, DownloadEntryState.needsAttention, reason: 'low-storage'),
      ]);
      expect(rig.active.map((n) => n.title).toSet(), {
        'A needs attention',
        'B needs attention',
        'C needs attention',
      });
    });

    test(
      'entries that leave update it silently; the last removes it',
      () async {
        final rig = _Rig();
        final a = rig.item('A');
        final b = rig.item('B');
        await rig.start([a, b]);
        await rig.set([rig.signInFailed(a), rig.signInFailed(b)]);
        final id = attentionNotificationId('librivox', 'signIn');
        expect(
          rig.fake.active[id]!.title,
          '2 downloads from LibriVox need attention',
        );
        // Resolved while the app is open: still kept true.
        rig.foreground = true;
        await rig.set([
          rig.to(a, DownloadEntryState.active),
          rig.signInFailed(b),
        ]);
        expect(rig.fake.active[id]!.title, 'B needs attention');
        expect(rig.fake.shown.last.silent, isTrue);
        await rig.set([
          rig.to(a, DownloadEntryState.active),
          rig.to(b, DownloadEntryState.active),
        ]);
        expect(rig.fake.active, isEmpty);
      },
    );
  });

  group('switches, permission, text entries', () {
    test('"Download finished" off: no finished, attention still', () async {
      final rig = _Rig();
      await rig.switches.setOn(DownloadNotificationType.finished, on: false);
      final a = rig.item('A');
      final b = rig.item('B');
      final c = rig.item('C');
      await rig.start([a, b, c]);
      await rig.set([
        rig.to(a, DownloadEntryState.finished),
        rig.to(b, DownloadEntryState.finished),
        rig.signInFailed(c),
      ]);
      expect(rig.active.map((n) => n.title), ['C needs attention']);
      expect(rig.watcher.burstBookIds, isEmpty);
    });

    test('"Needs attention" off: no attention, finished still', () async {
      final rig = _Rig();
      await rig.switches.setOn(DownloadNotificationType.attention, on: false);
      final a = rig.item('A');
      final b = rig.item('B');
      await rig.start([a, b]);
      await rig.set([
        rig.to(a, DownloadEntryState.finished),
        rig.signInFailed(b),
      ]);
      expect(rig.active.map((n) => n.title), ['A is ready']);
    });

    test('refused permission: nothing posted, nothing breaks', () async {
      final rig = _Rig();
      rig.fake.current = NotificationPermissionStatus.denied;
      final a = rig.item('A');
      final b = rig.item('B');
      final c = rig.item('C');
      await rig.start([a, b, c]);
      await rig.set([
        rig.to(a, DownloadEntryState.finished),
        rig.signInFailed(b),
        c,
      ]);
      expect(rig.fake.shown, isEmpty);
      expect(rig.fake.requests, 0, reason: 'never prompts');
      // Allowed later: the next finish is the first of its burst.
      rig.fake.current = NotificationPermissionStatus.granted;
      await rig.set([
        rig.to(a, DownloadEntryState.finished),
        rig.signInFailed(b),
        rig.to(c, DownloadEntryState.finished),
      ]);
      expect(rig.active.map((n) => n.title), ['C is ready']);
      expect(rig.fake.shown.single.silent, isFalse);
    });

    test('a failing platform never stops the watcher', () async {
      final rig = _Rig(platform: _BrokenNotifier());
      final a = rig.item('A');
      final b = rig.item('B');
      await rig.start([a, b]);
      await rig.set([rig.to(a, DownloadEntryState.finished), b]);
      await rig.set([
        rig.to(a, DownloadEntryState.finished),
        rig.to(b, DownloadEntryState.finished),
      ]);
      expect(rig.watcher.burstBookIds, isEmpty);
    });

    test('text entries post nothing, finished or failing', () async {
      final rig = _Rig();
      final a = rig.item('Text A', kind: DownloadKind.text);
      final b = rig.item('Text B', kind: DownloadKind.text);
      await rig.start([a, b]);
      await rig.set([
        rig.to(a, DownloadEntryState.finished),
        rig.signInFailed(b),
      ]);
      await rig.set([
        rig.to(a, DownloadEntryState.finished),
        rig.to(b, DownloadEntryState.needsAttention, reason: 'text-drm'),
      ]);
      expect(rig.fake.shown, isEmpty);
      expect(rig.fake.channels, isEmpty, reason: 'nothing was even tried');
    });
  });

  group('actions in the app', () {
    Future<LocalNotification> finishBook(
      WidgetTester tester,
      String bookId,
    ) async {
      final world = outcomeWorld;
      final active = world.item('Dracula', bookId: bookId);
      await startOutcomeApp(tester);
      await setOutcomeQueue(tester, [active]);
      await setOutcomeQueue(tester, [
        world.moved(active, DownloadEntryState.finished),
      ]);
      return world.withAction('Play');
    }

    testWidgets('Play plays the book, opens the player, is dismissed', (
      tester,
    ) async {
      final book = await testLibrary.addBook('Dracula');
      final n = await finishBook(tester, book.id);
      expect(n.title, 'Dracula is ready');
      await tapOutcomeAction(tester, 'Play');
      expect(find.byType(FullScreenPlayer), findsOneWidget);
      expect(testPlayer.backend.status.isSounding, isTrue);
      expect(testNotifier.active.containsKey(n.id), isFalse);
    });

    testWidgets('the body of a finished notification opens the book too', (
      tester,
    ) async {
      final book = await testLibrary.addBook('Dracula');
      final n = await finishBook(tester, book.id);
      await tapOutcomeBody(tester, n);
      expect(find.byType(FullScreenPlayer), findsOneWidget);
      expect(testNotifier.active.containsKey(n.id), isFalse);
    });

    testWidgets('Play for a book removed meanwhile opens Downloads only', (
      tester,
    ) async {
      final n = await finishBook(tester, 'gone-book');
      await tapOutcomeAction(tester, 'Play');
      expect(_where(tester), AppRoutes.downloads);
      expect(find.byType(FullScreenPlayer), findsNothing);
      expect(testPlayer.backend.status.isSounding, isFalse);
      expect(testNotifier.active.containsKey(n.id), isFalse);
      expect(find.textContaining('gone-book'), findsNothing);
    });

    testWidgets('Sign in opens the plugin sign-in; entries resume, it goes', (
      tester,
    ) async {
      pluginScenario.plugin('LibriVox');
      final world = outcomeWorld;
      final items = [
        for (final t in ['A', 'B', 'C']) world.item(t),
      ];
      await startOutcomeApp(tester, location: AppRoutes.settings);
      await setOutcomeQueue(tester, items);
      await setOutcomeQueue(tester, [
        for (final i in items)
          world.moved(
            i,
            DownloadEntryState.needsAttention,
            reason: 'auth-required',
            fix: DownloadManager.signInFix,
          ),
      ]);
      expect(world.activeOf(DownloadNotificationType.attention), hasLength(1));
      await tapOutcomeAction(tester, 'Sign in');
      expect(_where(tester), pluginDetailLocation('librivox'));
      expect(world.accounts.signIns, ['librivox']);
      expect(
        world.downloads.controller.calls,
        contains('resume-after-sign-in:librivox'),
      );
      expect(
        world.downloads.controller.current.every(
          (i) => i.entry.state == DownloadEntryState.active,
        ),
        isTrue,
      );
      expect(world.activeOf(DownloadNotificationType.attention), isEmpty);
    });

    testWidgets('Manage storage opens the storage view, with its heading', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final world = outcomeWorld;
      final a = world.item('Dracula');
      await startOutcomeApp(tester);
      await setOutcomeQueue(tester, [a]);
      await setOutcomeQueue(tester, [
        world.moved(
          a,
          DownloadEntryState.needsAttention,
          reason: 'low-storage',
        ),
      ]);
      await tapOutcomeAction(tester, 'Manage storage');
      expect(_where(tester), AppRoutes.libraryStorage);
      expect(find.byType(LibraryStorageScreen), findsOneWidget);
      final heading = tester.getSemantics(find.text('Storage used').first);
      expect(heading.getSemanticsData().flagsCollection.isHeader, isTrue);
      semantics.dispose();
    });

    testWidgets('Plugin settings opens the plugin; unknown plugin: Downloads', (
      tester,
    ) async {
      pluginScenario.plugin('LibriVox');
      final world = outcomeWorld;
      final a = world.item('A');
      final b = world.item('B', pluginId: 'nobody');
      await startOutcomeApp(tester);
      await setOutcomeQueue(tester, [a, b]);
      await setOutcomeQueue(tester, [
        for (final i in [a, b])
          world.moved(
            i,
            DownloadEntryState.needsAttention,
            reason: 'plugin-settings-auth-required',
            fix: PluginSettingsAttentionFix.settingsOnly,
          ),
      ]);
      final notes = world.activeOf(DownloadNotificationType.attention);
      expect(notes, hasLength(2));
      LocalNotification of(String title) =>
          notes.firstWhere((n) => n.title == '$title needs attention');
      final forA = of('A');
      testNotifier.tap(actionId: forA.actions.single.id, payload: forA.payload);
      await tester.pumpAndSettle();
      expect(_where(tester), pluginDetailLocation('librivox'));
      final forB = of('B');
      testNotifier.tap(actionId: forB.actions.single.id, payload: forB.payload);
      await tester.pumpAndSettle();
      expect(_where(tester), AppRoutes.downloads);
      expect(world.accounts.signIns, isEmpty);
    });

    testWidgets('the body of an attention notification opens Downloads', (
      tester,
    ) async {
      final world = outcomeWorld;
      final a = world.item('Dracula');
      await startOutcomeApp(tester, location: AppRoutes.settings);
      await setOutcomeQueue(tester, [a]);
      await setOutcomeQueue(tester, [
        world.moved(
          a,
          DownloadEntryState.needsAttention,
          reason: 'auth-required',
          fix: DownloadManager.signInFix,
        ),
      ]);
      final n = world.activeOf(DownloadNotificationType.attention).single;
      await tapOutcomeBody(tester, n);
      expect(_where(tester), AppRoutes.downloads);
      expect(world.accounts.signIns, isEmpty);
    });

    testWidgets('malformed payloads open Downloads and do nothing else', (
      tester,
    ) async {
      final book = await testLibrary.addBook('Dracula');
      await finishBook(tester, book.id);
      final before = testNotifier.active.length;
      for (final bad in [
        '/player/${book.id}/x',
        '/player/../${book.id}',
        '/plugins/librivox/settings?x=https://evil.example',
        '/library/storage#x',
        'golpo://player/${book.id}',
        '',
        '\u0000',
        'x' * 400,
      ]) {
        await startOver(tester);
        testNotifier.tap(actionId: bad, payload: bad);
        await tester.pumpAndSettle();
        expect(_where(tester), AppRoutes.downloads, reason: bad);
      }
      expect(find.byType(FullScreenPlayer), findsNothing);
      expect(testPlayer.backend.status.isSounding, isFalse);
      expect(outcomeWorld.accounts.signIns, isEmpty);
      expect(testNotifier.active.length, before, reason: 'none dismissed');
    });
  });
}

/// Goes back to the Settings tab, so the next landing on Downloads shows.
Future<void> startOver(WidgetTester tester) async {
  GoRouter.of(tester.element(find.byType(Navigator).first))
      .go(AppRoutes.settings);
  await tester.pumpAndSettle();
}
