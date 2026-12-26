/// The "finished" and "needs attention" notifications of audiobook downloads
/// (task 3.29 of add-search-and-downloads; design D13 and D16, downloads spec
/// "Download finished and needs-attention notifications").
///
/// [DownloadOutcomeNotifications] watches the same queue the Downloads tab
/// reads ([DownloadsController.items]) and posts through the
/// [DownloadNotifier] of task 3.26, so the "Download finished" and "Needs
/// attention" switches, their channels and a refused permission decide what
/// shows (a refused permission: nothing, and nothing breaks).
///
/// * Finished: one notification per book, "Dracula is ready", with "Play"
///   (and a body tap) linking to `/player/<bookId>`. Books that finish
///   within [DownloadsPolicy.finishedBurstWindow] of each other are one
///   burst: they share a group whose summary says "5 audiobooks are ready"
///   and lists the titles, and only the first makes a sound.
/// * Needs attention: coalesced per plugin and fix. One notification covers
///   every audiobook entry of a plugin that needs the same fix: its title is
///   the book ("Dracula needs attention") or the count ("3 downloads from
///   LibriVox need attention"), its body the Downloads tab's own sentence
///   for the failure code, its one button the fix's destination, its body
///   tap the Downloads tab. It is updated silently as entries join or leave
///   and removed when none is left; it alerts again only after
///   [DownloadsPolicy.attentionQuietWindow].
/// * Text entries post none ([DownloadKindSurfaces.postsSurfaces]).
/// * While the app is in the foreground nothing new is posted (the
///   Downloads tab shows it); a shown attention notification is still
///   updated or removed so it never states something stale.
/// * What was already finished or failing when the watch starts (a launch)
///   is not announced again.
///
/// Text rule: titles, counts and fixed wording only. Never a URL, host,
/// token, key, file path or plugin message: a failure is worded by its code
/// through [DownloadsText.attentionFor] (unknown codes get the generic
/// sentence), plugin names are the installed plugin's display name, made
/// plain and cut like the Downloads tab's. Links carry ids only and every id
/// is checked before it is put in one.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:golpo/features/downloads/download_notifier.dart';
import 'package:golpo/features/downloads/downloads_fix_actions.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_policy.dart';
import 'package:golpo/features/downloads/downloads_text.dart';
import 'package:golpo/features/downloads/notification_routing.dart';
import 'package:golpo/features/downloads/outside_app_text.dart';
import 'package:golpo/platform/notifications/flutter_local_notifier.dart';
import 'package:golpo_core/golpo_core.dart';

/// The words of the finished and attention notifications.
abstract final class DownloadOutcomeText {
  /// "Dracula is ready".
  static String ready(String title) => '$title is ready';

  /// The body of a finished notification.
  static const readyBody = 'Downloaded to your library';

  /// "5 audiobooks are ready".
  static String readyCount(int n) => '$n audiobooks are ready';

  /// "Dracula needs attention".
  static String needsAttention(String title) => '$title needs attention';

  /// "3 downloads from LibriVox need attention" ("3 downloads need
  /// attention" when the plugin has no name to show).
  static String needAttentionCount(int n, String? plugin) => plugin == null
      ? '$n downloads need attention'
      : '$n downloads from $plugin need attention';

  /// The body of a coalesced notification whose entries failed differently.
  static const mixedReasons = 'Open Downloads to see what each one needs.';

  /// The last line of a list that was cut: "and 3 more".
  static String more(int n) => 'and $n more';

  /// The buttons.
  static const play = DownloadsText.play;
  static const signIn = DownloadsText.signIn;
  static const manageStorage = StorageShortfall.action;
  static const pluginSettings = PluginSettingsFixStrings.pluginSettings;
  static const openDownloads = 'Open Downloads';
}

/// The id of the finished group's summary. The Android progress notification
/// owns 3160 and 3161 and the sleep timer 4090.
const int finishedSummaryNotificationId = 3170;

/// The Android group and iOS thread of the finished notifications.
const String finishedNotificationGroup = 'golpo.downloads.finished';

/// The id of the finished notification of [bookId]: stable across launches,
/// in 1100000000 to 1199999999 (no other notification of the app is there).
int finishedNotificationId(String bookId) =>
    1100000000 + _hash('finished/$bookId') % 100000000;

/// The id of the attention notification of [pluginId] and [fix], in
/// 1200000000 to 1299999999.
int attentionNotificationId(String pluginId, String fix) =>
    1200000000 + _hash('attention/$pluginId/$fix') % 100000000;

/// 32-bit FNV-1a over the UTF-16 code units of [text].
int _hash(String text) {
  var h = 0x811c9dc5;
  for (final unit in text.codeUnits) {
    h = ((h ^ unit) * 0x01000193) & 0xffffffff;
  }
  return h;
}

/// The form of a book title that may show outside the app.
String _shown(String text) => OutsideAppText.title(text);

/// The fix a needs-attention notification links to.
enum AttentionNotificationFix {
  signIn,
  manageStorage,
  pluginSettings,
  downloads;

  /// The fix of [item]: the first button its Downloads row offers.
  static AttentionNotificationFix of(DownloadItem item) =>
      switch (attentionFixesFor(item).first) {
        AttentionFix.signIn => signIn,
        AttentionFix.manageStorage => manageStorage,
        AttentionFix.pluginSettings => pluginSettings,
        // A row with "Try again" also offers "Plugin settings": the
        // notification links to the settings, the one place it can open.
        AttentionFix.tryAgain => pluginSettings,
        // "Retry" and "Remove" act on the row itself: the notification
        // opens the Downloads tab, where they are.
        AttentionFix.retry || AttentionFix.remove => downloads,
      };
}

/// One notification as it will be posted.
@immutable
final class OutcomeNotification {
  const OutcomeNotification({
    required this.type,
    required this.id,
    required this.title,
    required this.body,
    required this.payload,
    this.actions = const [],
    this.lines = const [],
    this.groupKey,
    this.groupSummary = false,
    this.silent = false,
    this.category,
  });

  final DownloadNotificationType type;
  final int id;
  final String title;
  final String body;
  final String payload;
  final List<LocalNotificationAction> actions;
  final List<String> lines;
  final String? groupKey;
  final bool groupSummary;
  final bool silent;
  final String? category;

  /// A copy that makes no sound.
  OutcomeNotification quiet() => OutcomeNotification(
    type: type,
    id: id,
    title: title,
    body: body,
    payload: payload,
    actions: actions,
    lines: lines,
    groupKey: groupKey,
    groupSummary: groupSummary,
    silent: true,
    category: category,
  );

  /// Every text the notification carries, for checks.
  Iterable<String> get texts => [
    title,
    body,
    payload,
    ...lines,
    for (final a in actions) ...[a.id, a.label],
    ?groupKey,
    ?category,
  ];
}

/// The finished notification of [item], or null for a text entry. A book id
/// that is not well formed gets no Play button and a body tap that opens
/// the Downloads tab.
OutcomeNotification? finishedNotificationFor(
  DownloadItem item, {
  bool silent = false,
}) {
  if (!item.entry.kind.postsSurfaces) return null;
  final bookId = item.entry.bookId;
  final playable = isNotificationLinkId(bookId);
  final link = playable
      ? playNotificationLink(bookId)
      : downloadsNotificationLink;
  return OutcomeNotification(
    type: DownloadNotificationType.finished,
    id: finishedNotificationId(bookId),
    title: DownloadOutcomeText.ready(_shown(item.entry.title)),
    body: DownloadOutcomeText.readyBody,
    payload: link,
    actions: [
      if (playable)
        LocalNotificationAction(
          id: link,
          label: DownloadOutcomeText.play,
          spokenLabel: DownloadsText.label(
            DownloadOutcomeText.play,
            OutsideAppText.buttonTitle(item.entry.title),
          ),
        ),
    ],
    groupKey: finishedNotificationGroup,
    silent: silent,
    category: playable ? iosPlayCategory : null,
  );
}

/// The summary of a burst of finished [titles] (shown titles, oldest first).
OutcomeNotification finishedSummaryFor(List<String> titles) =>
    OutcomeNotification(
      type: DownloadNotificationType.finished,
      id: finishedSummaryNotificationId,
      title: DownloadOutcomeText.readyCount(titles.length),
      body: titles.join(', '),
      payload: downloadsNotificationLink,
      lines: _listed(titles),
      groupKey: finishedNotificationGroup,
      groupSummary: true,
      silent: true,
    );

List<String> _listed(List<String> titles) {
  const max = DownloadsPolicy.maxNotificationLines;
  if (titles.length <= max) return titles;
  return [
    ...titles.take(max - 1),
    DownloadOutcomeText.more(titles.length - (max - 1)),
  ];
}

/// The key that coalesces attention entries: the plugin and the fix.
typedef AttentionKey = ({String pluginId, AttentionNotificationFix fix});

/// The key of [item].
AttentionKey attentionKeyOf(DownloadItem item) =>
    (pluginId: item.entry.pluginId, fix: AttentionNotificationFix.of(item));

/// The one notification of [items], which all share [key] (at least one).
OutcomeNotification attentionNotificationFor(
  AttentionKey key,
  List<DownloadItem> items,
) {
  assert(items.isNotEmpty, 'an attention notification needs an entry');
  final titles = [for (final i in items) _shown(i.entry.title)];
  final reasons = {for (final i in items) DownloadsText.attention(i)};
  final name = items.map((i) => i.sourceName).nonNulls.firstOrNull;
  final shownName = OutsideAppText.name(name);
  final pluginId = key.pluginId;
  final validPlugin = isNotificationLinkId(pluginId);
  final (String link, String label) = switch (key.fix) {
    AttentionNotificationFix.signIn when validPlugin => (
      signInNotificationLink(pluginId),
      DownloadOutcomeText.signIn,
    ),
    AttentionNotificationFix.pluginSettings when validPlugin => (
      pluginSettingsNotificationLink(pluginId),
      DownloadOutcomeText.pluginSettings,
    ),
    AttentionNotificationFix.manageStorage => (
      manageStorageNotificationLink,
      DownloadOutcomeText.manageStorage,
    ),
    _ => (downloadsNotificationLink, DownloadOutcomeText.openDownloads),
  };
  return OutcomeNotification(
    type: DownloadNotificationType.attention,
    id: attentionNotificationId(pluginId, key.fix.name),
    title: items.length == 1
        ? DownloadOutcomeText.needsAttention(titles.single)
        : DownloadOutcomeText.needAttentionCount(items.length, shownName),
    body: reasons.length == 1
        ? reasons.single
        : DownloadOutcomeText.mixedReasons,
    payload: downloadsNotificationLink,
    lines: items.length == 1 ? const [] : _listed(titles),
    actions: [
      LocalNotificationAction(
        id: link,
        label: label,
        spokenLabel: _attentionSpoken(key.fix, label, items),
      ),
    ],
  );
}

/// The button's spoken text: "Sign in to continue Dracula" for a sign-in, the
/// button's own words for the others when they say what they do ("Manage
/// storage"), and "Open Downloads" for a group. One title only: a button of a
/// coalesced notification covers several.
String? _attentionSpoken(
  AttentionNotificationFix fix,
  String label,
  List<DownloadItem> items,
) {
  if (items.length != 1 || fix != AttentionNotificationFix.signIn) return null;
  return '$label to continue ${OutsideAppText.buttonTitle(items.single.entry.title)}';
}

final class _Finished {
  _Finished(this.bookId, this.title);

  final String bookId;
  final String title;
}

final class _Attention {
  _Attention(this.ids, this.alertedAt);

  Set<String> ids;
  DateTime alertedAt;
}

/// Watches the queue and posts the finished and attention notifications.
final class DownloadOutcomeNotifications {
  DownloadOutcomeNotifications({
    required this.controller,
    required this.notifier,
    required this.clock,
    required this.inForeground,
    required this.taps,
  });

  final DownloadsController controller;
  final DownloadNotifier notifier;
  final Clock clock;

  /// Whether the app is on screen now.
  final bool Function() inForeground;

  /// The taps on the app's notifications (to dismiss a book's notification
  /// once it was played).
  final Stream<LocalNotificationTap> taps;

  StreamSubscription<List<DownloadItem>>? _items;
  StreamSubscription<LocalNotificationTap>? _taps;
  Future<void> _work = Future.value();
  Map<String, DownloadEntryState>? _known;
  final List<_Finished> _burst = [];
  DateTime? _lastFinish;
  final Map<AttentionKey, _Attention> _attention = {};

  /// The finished notifications of the current burst, by book id (for
  /// tests and the summary).
  List<String> get burstBookIds => [for (final f in _burst) f.bookId];

  /// Starts watching. Call once.
  void start() {
    _items = controller.items.listen(
      (items) => _enqueue(() => _onItems(items)),
    );
    _taps = taps.listen((tap) => _enqueue(() => _onTap(tap)));
  }

  /// Completes when everything received so far is handled.
  Future<void> get settled => _work;

  Future<void> dispose() async {
    await _items?.cancel();
    await _taps?.cancel();
  }

  void _enqueue(Future<void> Function() step) {
    _work = _work.then((_) => step()).catchError((Object error) {
      debugPrint('Download notification not updated: ${error.runtimeType}');
    });
  }

  Future<void> _onItems(List<DownloadItem> all) async {
    final items = [
      for (final i in all)
        if (i.pending == null && i.entry.kind.postsSurfaces) i,
    ];
    final known = _known;
    _known = {for (final i in items) i.id: i.entry.state};
    if (known == null) return; // What was there at launch is not news.
    final foreground = inForeground();
    for (final item in items) {
      if (item.entry.state == DownloadEntryState.finished &&
          known[item.id] != DownloadEntryState.finished &&
          !foreground) {
        await _finished(item);
      }
    }
    final groups = <AttentionKey, List<DownloadItem>>{};
    final fresh = <AttentionKey>{};
    for (final item in items) {
      if (item.entry.state != DownloadEntryState.needsAttention) continue;
      final key = attentionKeyOf(item);
      (groups[key] ??= []).add(item);
      if (known[item.id] != DownloadEntryState.needsAttention) fresh.add(key);
    }
    for (final key in {..._attention.keys, ...groups.keys}) {
      await _attentionChanged(
        key,
        groups[key] ?? const [],
        isNew: fresh.contains(key),
        foreground: foreground,
      );
    }
  }

  Future<void> _finished(DownloadItem item) async {
    final now = clock.now();
    final last = _lastFinish;
    if (last != null &&
        now.difference(last) > DownloadsPolicy.finishedBurstWindow) {
      // A new burst: the old summary's count is no longer true.
      if (_burst.length > 1) {
        await notifier.cancel(finishedSummaryNotificationId);
      }
      _burst.clear();
    }
    _burst.removeWhere((f) => f.bookId == item.entry.bookId);
    final notification = finishedNotificationFor(
      item,
      silent: _burst.isNotEmpty,
    );
    if (notification == null || !await _post(notification)) return;
    _lastFinish = now;
    _burst.add(_Finished(item.entry.bookId, _shown(item.entry.title)));
    await _postSummary();
  }

  Future<void> _postSummary() async {
    if (_burst.length < 2) {
      await notifier.cancel(finishedSummaryNotificationId);
      return;
    }
    await _post(finishedSummaryFor([for (final f in _burst) f.title]));
  }

  Future<void> _attentionChanged(
    AttentionKey key,
    List<DownloadItem> items, {
    required bool isNew,
    required bool foreground,
  }) async {
    final shown = _attention[key];
    final id = attentionNotificationId(key.pluginId, key.fix.name);
    if (items.isEmpty) {
      if (shown != null) {
        _attention.remove(key);
        await notifier.cancel(id);
      }
      return;
    }
    final ids = {for (final i in items) i.id};
    if (shown == null) {
      if (!isNew || foreground) return;
      final now = clock.now();
      if (await _post(attentionNotificationFor(key, items))) {
        _attention[key] = _Attention(ids, now);
      }
      return;
    }
    if (setEquals(ids, shown.ids)) return;
    final now = clock.now();
    final alert =
        isNew &&
        !foreground &&
        now.difference(shown.alertedAt) > DownloadsPolicy.attentionQuietWindow;
    final notification = attentionNotificationFor(key, items);
    if (await _post(alert ? notification : notification.quiet())) {
      shown.ids = ids;
      if (alert) shown.alertedAt = now;
    }
  }

  Future<void> _onTap(LocalNotificationTap tap) async {
    if (tap.inBackground) return;
    final link = linkOfTap(tap);
    if (link is! PlayBookLink) return;
    final bookId = link.bookId;
    await notifier.cancel(finishedNotificationId(bookId));
    final before = _burst.length;
    _burst.removeWhere((f) => f.bookId == bookId);
    if (_burst.length != before) await _postSummary();
  }

  Future<bool> _post(OutcomeNotification n) => notifier.post(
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
