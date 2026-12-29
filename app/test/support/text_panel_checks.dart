// What the tests and BDD steps of the controls over the text check
// (add-companion-texts task 2.33).
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/frosted_panel.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/player_scrubber.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import 'player_text_harness.dart';
import 'player_text_layout_harness.dart';

/// The panel on the screen.
Rect panelRect(WidgetTester tester) =>
    tester.getRect(find.byType(FrostedPanel));

/// The colour the panel lays over what is behind it.
Color panelTint(WidgetTester tester) {
  final box = tester.widget<DecoratedBox>(
    find
        .descendant(
          of: find.byType(BackdropFilter),
          matching: find.byType(DecoratedBox),
        )
        .first,
  );
  return (box.decoration as BoxDecoration).color!;
}

/// The system asks for high contrast until the test ends.
void askForHighContrast(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(highContrast: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

/// Every control of the player and what a screen reader says for it.
final Map<Key, Matcher> _controls = {
  playerPreviousChapterKey: equals('Previous chapter'),
  playerChapterButtonKey: startsWith('Chapter '),
  playerNextChapterKey: equals('Next chapter'),
  playerScrubberKey: matches(r'^Position, .+ left in book$'),
  playerSpeedKey: matches(r'^Speed, [\d.]+ times$'),
  playerSkipBackKey: matches(r'^Skip back \d+ seconds$'),
  playerPlayPauseKey: anyOf('Play', 'Pause'),
  playerSkipForwardKey: matches(r'^Skip forward \d+ seconds$'),
  playerBookmarksKey: equals('Bookmarks'),
  playerOutputKey: startsWith('Output: '),
};

/// The controls the slim row may put behind its "More controls" button.
final _mayFold = <Key>{
  playerChapterButtonKey,
  playerSpeedKey,
  playerSleepTimerKey,
  playerBookmarksKey,
  playerOutputKey,
};

/// The controls that are behind the "More controls" button now.
Set<Key> foldedControls() =>
    _mayFold.where((key) => find.byKey(key).evaluate().isEmpty).toSet();

/// The panel is one row, at most about a quarter of the window high.
void expectOneSlimRow(WidgetTester tester) {
  final panel = panelRect(tester);
  final window = tester.view.physicalSize / tester.view.devicePixelRatio;
  expect(panel.bottom, window.height);
  expect(panel.height, lessThanOrEqualTo(window.height * 0.26));
  final folded = foldedControls();
  for (final key in _controls.keys) {
    if (folded.contains(key)) continue;
    final rect = tester.getRect(find.byKey(key));
    expect(
      rect.center.dy,
      closeTo(tester.getRect(find.byKey(playerPlayPauseKey)).center.dy, 1),
      reason: '$key is on the one row',
    );
  }
}

/// Opens the menu of the slim row.
Future<void> openMoreControls(WidgetTester tester) async {
  await tester.tap(find.byKey(playerMoreKey));
  await settleText(tester);
}

/// Every control is on the panel, inside the screen, can be tapped without
/// scrolling, is at least 44 by 44 points, overlaps no other and has its
/// spoken label. On the slim row some may be in the menu of its "More
/// controls" button instead, one tap away.
Future<void> expectControlsOnPanel(
  WidgetTester tester, {
  bool sleepRunning = false,
}) async {
  final panel = panelRect(tester).inflate(0.5);
  final handle = tester.ensureSemantics();
  await tester.pump();
  final rects = <Key, Rect>{};
  final controls = {
    ..._controls,
    playerSleepTimerKey: sleepRunning
        ? matches(r'^Sleep timer, .+ left$')
        : equals('Sleep timer'),
  };
  final more = find.byKey(playerMoreKey);
  final folded = more.evaluate().isEmpty ? <Key>{} : foldedControls();
  if (more.evaluate().isNotEmpty) {
    expect(folded, isNotEmpty);
    expect(more.hitTestable(), findsOneWidget);
    controls[playerMoreKey] = anything;
  }
  for (final MapEntry(:key, value: label) in controls.entries) {
    if (folded.contains(key)) continue;
    final finder = find.byKey(key);
    expect(finder.hitTestable(), findsOneWidget, reason: '$key');
    final rect = tester.getRect(finder);
    expect(rect.width, greaterThanOrEqualTo(43.99), reason: '$key');
    expect(rect.height, greaterThanOrEqualTo(43.99), reason: '$key');
    expect(panel.contains(rect.topLeft), isTrue, reason: '$key');
    expect(panel.contains(rect.bottomRight), isTrue, reason: '$key');
    for (final MapEntry(key: other, value: taken) in rects.entries) {
      final both = rect.intersect(taken);
      expect(
        both.width <= 0.5 || both.height <= 0.5,
        isTrue,
        reason: '$key overlaps $other',
      );
    }
    rects[key] = rect;
    expect(tester.getSemantics(finder).label, label, reason: '$key');
  }
  if (folded.isNotEmpty) {
    await openMoreControls(tester);
    for (final key in folded) {
      final entry = find.ancestor(
        of: find.byKey(key),
        matching: find.byType(PopupMenuItem<void>),
      );
      await tester.ensureVisible(entry);
      await tester.pump();
      expect(entry.hitTestable(), findsOneWidget, reason: '$key');
      expect(tester.getSize(entry).height, greaterThanOrEqualTo(43.99));
      expect(
        tester.getSemantics(find.byKey(key)).label,
        controls[key],
        reason: '$key',
      );
    }
    await tester.tapAt(const Offset(4, 4));
    await settleText(tester);
    expect(find.byType(PopupMenuItem<void>), findsNothing);
  }
  handle.dispose();
}

/// Scrolls the four-chapter text to its very end.
Future<void> scrollToTextEnd(WidgetTester tester) async {
  // From far enough above that the end is reached by scrolling, not landed on.
  await readerController(tester)
      .jumpTo(const TextLocation(chapterIndex: 3, blockIndex: 12));
  await settleText(tester);
  final position = tester
      .state<ScrollableState>(
        find
            .descendant(
              of: find.byType(CustomScrollView).first,
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position;
  // The list is lazy: its end is known once the last rows are built.
  while (position.pixels < position.maxScrollExtent) {
    position.jumpTo(position.maxScrollExtent);
    await settleText(tester);
  }
}

/// Whether a line of the text is behind the panel.
bool textBehindPanel(WidgetTester tester) {
  final panel = panelRect(tester);
  return find
      .descendant(
        of: find.byType(CustomScrollView).first,
        matching: find.byType(RichText),
      )
      .evaluate()
      .any((e) => tester.getRect(find.byWidget(e.widget)).overlaps(panel));
}

/// What the running scenario noted.
class TextPanelScenario {
  /// Whether text was behind the panel ([textBehindPanel]).
  bool textUnderPanel = false;

  /// The lower edges of the followed paragraph while the audio advanced.
  final List<double> followedBottoms = [];
}

TextPanelScenario? _scenario;

TextPanelScenario get textPanelScenario {
  if (_scenario == null) addTearDown(() => _scenario = null);
  return _scenario ??= TextPanelScenario();
}

/// How much of the window the follow scenario covers.
const double coveredHeight = 160;

/// Where the covered part begins.
double coveredTop(WidgetTester tester) =>
    tester.view.physicalSize.height / tester.view.devicePixelRatio -
    coveredHeight;
