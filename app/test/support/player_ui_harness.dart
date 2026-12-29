import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/player/playback_settings_screen.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/player_scrubber.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart' show BackendCall;
import 'package:material_ui/material_ui.dart';

import 'library_harness.dart';
import 'library_reveal.dart';
import 'player_harness.dart';
import 'shell_harness.dart';

/// What a scenario noted about the running player before it rotated.
class PlayerSnapshot {
  PlayerSnapshot({
    required this.calls,
    required this.position,
    required this.playerElement,
  });

  /// The audio backend's calls so far.
  final List<BackendCall> calls;
  final Duration position;

  /// The element of the player widget (a rebuilt route makes a new one).
  final Element playerElement;
}

/// What a player-ui scenario has said about its book so far.
class PlayerScenario {
  String title = 'Dune';
  String author = 'Frank Herbert';
  bool withChapters = true;

  /// The cover of the book: a path under the test storage root whose bytes
  /// are in `testLibrary.coverFiles`; null for a book without a cover.
  String? coverPath;

  /// The titles of the first chapters; null for the default ones.
  List<String>? chapterTitles;

  /// Chapters of a book with chapters, each of the same length; two by
  /// default.
  int chapterCount = 2;
  Duration? skipBack;
  Duration? skipForward;

  /// Whether the book is seeded, loaded and playing.
  bool loaded = false;

  /// The player as it was before the device rotated.
  PlayerSnapshot? beforeRotation;

  /// Whether the book is a two-file book whose first file is missing, so
  /// loading it ends in an error.
  bool fileError = false;

  /// The semantics tree, kept on for a scenario that has a screen reader on.
  SemanticsHandle? screenReader;

  /// The engine's position before the step under test acted.
  Duration? positionBefore;

  /// The semantics nodes the screen reader walked over, in order.
  List<SemanticsNode> walked = const [];

  /// The semantics node a screen reader focused on the settings screen.
  SemanticsNode? focusedNode;

  /// The ids of the books a queue scenario queued, in order.
  List<String> queueIds = const [];

  /// The held scrubber drag (finger down, not released), if any.
  TestGesture? scrubDrag;

  /// The (elapsed, chapter remaining, book left) texts seen while audio
  /// advanced, one entry per second.
  final List<(String, String, String)> timesSeen = [];
}

PlayerScenario? _scenario;

/// The scenario state of the running test, created on first use.
PlayerScenario get playerScenario {
  if (_scenario == null) {
    _scenario = PlayerScenario();
    addTearDown(() => _scenario = null);
  }
  return _scenario!;
}

/// [count] chapters of equal length covering the hour-long file; the first
/// two are `Opening` and `The Desert Planet`, the rest `Chapter N`.
List<NewBookChapter> _chapters(int count, [List<String>? titles]) {
  final length = 3600000 ~/ count;
  return [
    for (var i = 0; i < count; i++)
      NewBookChapter(
        title: titles != null && i < titles.length
            ? titles[i]
            : switch (i) {
                0 => 'Opening',
                1 => 'The Desert Planet',
                _ => 'Chapter ${i + 1}',
              },
        startMs: i * length,
        endMs: i == count - 1 ? 3600000 : (i + 1) * length,
      ),
  ];
}

/// The provider container of the running app.
ProviderContainer appContainer(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));

/// The playback engine of the running app (it must exist already).
PlaybackEngine appEngine(WidgetTester tester) =>
    appContainer(tester).read(playbackEngineProvider).requireValue;

/// Lets the engine's queued work and the drift queries behind it finish.
Future<void> settlePlayer(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
}

/// Seeds the scenario's book, starts the app, taps the book in the Library
/// (which loads and plays it and opens the full-screen player), closes the
/// full-screen player again (so the mini player shows) and applies the skip
/// intervals. Does nothing when that has happened already.
Future<void> ensureBookLoaded(WidgetTester tester) async {
  final scenario = playerScenario;
  if (scenario.loaded) return;
  scenario.loaded = true;
  final book = await testLibrary.repository.createBook(
    NewBook(
      title: scenario.title,
      author: scenario.author,
      coverPath: scenario.coverPath,
      files: [
        const NewBookFile(relativePath: 'a.mp3', durationMs: 3600000),
        if (scenario.fileError)
          const NewBookFile(relativePath: 'b.mp3', durationMs: 3600000),
      ],
      chapters: scenario.withChapters && !scenario.fileError
          ? _chapters(scenario.chapterCount, scenario.chapterTitles)
          : const [],
    ),
  );
  if (scenario.fileError) {
    testPlayer.backend.missingLocations.add(
      '$testStorageRoot/Books/${book.id}/a.mp3',
    );
  }
  final pumped = golpoAppPumped;
  await ensureGolpoApp(tester);
  if (pumped) await tester.pumpAndSettle();
  await revealInLibrary(tester, find.text(scenario.title));
  await tester.tap(find.text(scenario.title));
  await settlePlayer(tester);
  await tester.pumpAndSettle();
  if (find.byKey(playerCloseKey).evaluate().isNotEmpty) {
    await tester.tap(find.byKey(playerCloseKey));
    await tester.pumpAndSettle();
  }
  final engine = ProviderScope.containerOf(
    tester.element(find.byType(MaterialApp)),
  ).read(playbackEngineProvider).requireValue;
  final back = scenario.skipBack;
  final forward = scenario.skipForward;
  if (back != null) await engine.setSkipBackInterval(back);
  if (forward != null) await engine.setSkipForwardInterval(forward);
  await settlePlayer(tester);
}

/// Opens the full-screen player by tapping the mini player, unless it is
/// open already.
Future<void> ensurePlayerOpen(WidgetTester tester) async {
  await ensureBookLoaded(tester);
  if (find.byKey(playerCoverKey).evaluate().isNotEmpty) return;
  await tester.tap(find.byKey(miniPlayerOpenKey));
  await tester.pumpAndSettle();
}

/// Checks the landscape arrangement: the cover is in the left half, the
/// titles, transport controls and four-control row are right of it, in
/// reading order from top to bottom, and the close control is still there.
void expectCoverLeftControlsRight(WidgetTester tester) {
  final window = tester.view.physicalSize / tester.view.devicePixelRatio;
  final cover = tester.getRect(find.byKey(playerCoverKey));
  expect(cover.right, lessThan(window.width / 2), reason: 'cover on the left');
  final tops = <double>[];
  for (final key in [playerTitleKey, playerPlayPauseKey, playerSpeedKey]) {
    final rect = tester.getRect(find.byKey(key));
    expect(rect.left, greaterThanOrEqualTo(cover.right), reason: '$key');
    tops.add(rect.top);
  }
  expect(tops, orderedEquals([...tops]..sort()), reason: 'reading order');
  expect(find.byKey(playerCloseKey), findsOneWidget);
}

/// The controls a listener must always be able to reach.
const playerTappableKeys = [
  playerCloseKey,
  playerChapterButtonKey,
  playerPreviousChapterKey,
  playerSkipBackKey,
  playerPlayPauseKey,
  playerSkipForwardKey,
  playerNextChapterKey,
  playerSpeedKey,
  playerSleepTimerKey,
  playerBookmarksKey,
  playerOutputKey,
];

/// Every text and control whose boxes must not overlap each other.
const playerPartKeys = [
  playerTitleKey,
  playerAuthorKey,
  playerChapterButtonKey,
  playerElapsedKey,
  playerChapterRemainingKey,
  playerBookRemainingKey,
  playerPreviousChapterKey,
  playerSkipBackKey,
  playerPlayPauseKey,
  playerSkipForwardKey,
  playerNextChapterKey,
  playerSpeedKey,
  playerSleepTimerKey,
  playerBookmarksKey,
  playerOutputKey,
];

/// Checks the player at the current size: no exception, no two parts
/// overlapping, and every control can be brought into view and tapped.
Future<void> expectPlayerUsable(WidgetTester tester, String reason) async {
  expect(tester.takeException(), isNull, reason: reason);
  expect(find.byKey(playerCloseKey).hitTestable(), findsOneWidget);
  final rects = {
    for (final key in playerPartKeys) key: tester.getRect(find.byKey(key)),
  };
  final keys = rects.keys.toList();
  for (var i = 0; i < keys.length; i++) {
    for (var j = i + 1; j < keys.length; j++) {
      final overlap = rects[keys[i]]!.intersect(rects[keys[j]]!);
      expect(
        overlap.width <= 0.5 || overlap.height <= 0.5,
        isTrue,
        reason: '$reason: ${keys[i]} overlaps ${keys[j]}',
      );
    }
  }
  for (final key in playerTappableKeys) {
    await tester.ensureVisible(find.byKey(key));
    await tester.pump();
    expect(
      find.byKey(key).hitTestable(),
      findsOneWidget,
      reason: '$reason $key',
    );
    final size = tester.getSize(find.byKey(key));
    expect(size.width, greaterThanOrEqualTo(44), reason: '$reason $key');
    expect(size.height, greaterThanOrEqualTo(44), reason: '$reason $key');
  }
  expect(tester.takeException(), isNull, reason: reason);
}

/// Turns the semantics tree on for the rest of the test, as a screen reader
/// does. Does nothing when it is on already.
void ensureScreenReader(WidgetTester tester) {
  final scenario = playerScenario;
  if (scenario.screenReader != null) return;
  scenario.screenReader = tester.ensureSemantics();
  // A scenario that forgets to turn it off must not fail the test.
  addTearDown(releaseScreenReader);
}

/// Turns the screen reader off again. The last step of a scenario that turned
/// it on calls this: the test framework fails a test that ends with the
/// semantics tree held.
void releaseScreenReader() {
  playerScenario.screenReader?.dispose();
  playerScenario.screenReader = null;
}

/// The semantics node of the widget with [key].
SemanticsNode nodeOf(WidgetTester tester, Key key) =>
    tester.getSemantics(find.byKey(key));

/// What a screen reader or switch does to the node of [key]: performs
/// [action] on it, failing when the node does not offer it.
void performSemantics(WidgetTester tester, Key key, SemanticsAction action) {
  final node = nodeOf(tester, key);
  expect(
    node.getSemanticsData().hasAction(action),
    isTrue,
    reason: '$key offers $action',
  );
  node.owner!.performAction(node.id, action);
}

/// The player's tooltip with [message]. The tooltip is for sighted users
/// (long press, hover) and stays out of the semantics, which carry the label
/// once, so `find.byTooltip` (which looks at the semantics) does not see it.
Finder byTooltipMessage(String message) => find.byWidgetPredicate(
  (widget) => widget is Tooltip && widget.message == message,
  description: 'Tooltip "$message"',
);

/// The transport controls in the order a screen reader moves over them.
const transportKeys = [
  playerPreviousChapterKey,
  playerSkipBackKey,
  playerPlayPauseKey,
  playerSkipForwardKey,
  playerNextChapterKey,
];

/// Opens the playback settings from the Settings tab, as a user does, unless
/// they are open already.
Future<void> openPlaybackSettings(WidgetTester tester) async {
  await ensureGolpoApp(tester);
  if (find.byKey(skipBackRowKey).evaluate().isNotEmpty) return;
  if (find.byKey(playbackSettingsRowKey).evaluate().isEmpty) {
    await tester.tap(navDestination('Settings'));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.byKey(playbackSettingsRowKey));
  await tester.pumpAndSettle();
}

/// What a screen reader says for [node]: its label, then "on" or "off" when
/// it is a switch.
String spokenText(SemanticsNode node) {
  final data = node.getSemanticsData();
  final state = switch (data.flagsCollection.isToggled) {
    Tristate.isTrue => ', on',
    Tristate.isFalse => ', off',
    Tristate.none => '',
  };
  return '${data.label}$state';
}

/// Taps the skip row at [rowKey] and then the choice of [seconds].
Future<void> chooseSkipInterval(
  WidgetTester tester,
  Key rowKey,
  int seconds,
) async {
  await tester.tap(find.byKey(rowKey));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(skipOptionKey(seconds)));
  await tester.pumpAndSettle();
}
