// The full-screen player over a fake reader, for the Cover / Text switch tests
// (task 2.15) and their BDD steps: the real app, the real player and tab
// store on the in-memory library, with the card port and the reader's opening
// replaced by fakes a test controls.
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/text/chrome/reader_chrome_providers.dart';
import 'package:golpo/features/player/text/chrome/reader_screen_body.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';
import 'package:golpo/features/player/text/follow_providers.dart';
import 'package:golpo/features/player/text/reader/reader_source.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo/features/player/text/reader_appearance_providers.dart';
import 'package:golpo/features/player/text/reader_text_styles.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../features/companion_text/fake_card_port.dart';
import '../features/player/text/reader_fixtures.dart';
import 'chrome_harness.dart' show FakeReaderPositions, chromeLink;
import 'player_harness.dart';
import 'player_ui_harness.dart';
import 'shell_harness.dart';

/// What the player-text scenario of the running test has said so far.
class PlayerTextScenario {
  /// The text: 4 chapters of 40 paragraphs, enough to scroll.
  FakeReaderSource source = FakeReaderSource(
    List.generate(4, (c) => plainChapter(c, 40, title: 'Title $c')),
  );
  final positions = FakeReaderPositions();

  /// The card port: linked or not.
  final port = FakeCardPort();

  /// Whether the book starts with a linked text.
  bool linked = true;

  /// Whether the linked text's file is gone (the card says "file missing"
  /// with [fixLabel]).
  bool fileMissing = false;
  String fixLabel = 'Download again';

  /// Whether the player is open on the Text tab already (remembered).
  bool rememberedText = false;

  /// What opening the text gives; the source by default. A test sets it to a
  /// throwing, hanging or garbage opener (task 2.16).
  Future<ReaderOpenOutcome> Function(void Function(double?) progress)? openWith;

  /// How many times the reader opened the text.
  int opens = 0;

  /// The backend's calls when the step under test started.
  List<Object>? callsBefore;

  /// The reader's scroll position before a swipe.
  double? scrollBefore;

  /// The reader's colours before the theme changed.
  ReaderTextStyles? stylesBefore;
}

PlayerTextScenario? _scenario;

PlayerTextScenario get playerTextScenario {
  if (_scenario == null) {
    addTearDown(() => _scenario = null);
  }
  return _scenario ??= PlayerTextScenario();
}

const _linkedState = CardLinked(
  LinkedTextView(
    title: 'Dune text',
    formatLabel: 'EPUB',
    sourceLabel: 'Project Gutenberg',
    sizeLabel: '1.1 MB',
    matchSummary: '2 of 2 audio chapters matched',
  ),
);

/// The overrides that put the fake reader and the card port under the app.
List<dynamic> playerTextOverrides({FakeCardPort? port}) {
  final s = playerTextScenario;
  final cardPort = port ?? s.port;
  return [
    companionTextCardPortProvider.overrideWithValue(cardPort),
    readerLinkProvider.overrideWith(
      (ref, id) => cardPort
          .watch(id)
          .map(
            (CompanionCardState state) =>
                state is CardUnlinked ? null : chromeLink,
          ),
    ),
    readerOpenFactoryProvider.overrideWith(
      (ref) async =>
          (textId) => (void Function(double?) progress) async {
            s.opens++;
            final custom = s.openWith;
            final ReaderOpenOutcome outcome = custom == null
                ? ReaderOpened(s.source)
                : await custom(progress);
            return outcome;
          },
    ),
    readerPositionsProvider.overrideWith((ref) async => s.positions),
    followMatchesProvider.overrideWith(
      (ref, id) => const Stream<FollowMatches>.empty(),
    ),
    readerAppearanceProvider.overrideWith(
      (ref) =>
          Stream.value(const ReaderAppearance(typeface: ReaderTypeface.sans)),
    ),
  ];
}

/// Link state of the card, as the player sees it.
void setLinked(bool linked) {
  playerTextScenario.linked = linked;
  playerTextScenario.port.emit(
    linked ? _cardStateOfLink() : const CardUnlinked(),
  );
}

CompanionCardState _cardStateOfLink() {
  final s = playerTextScenario;
  return s.fileMissing
      ? CardFileMissing(_linkedState.text, s.fixLabel)
      : _linkedState;
}

/// Pumps the app with the fakes under it and the player's book loaded, then
/// opens the full-screen player.
Future<void> openPlayerWithText(
  WidgetTester tester, {
  Override? connectivity,
}) async {
  final s = playerTextScenario;
  s.port.emit(s.linked ? _cardStateOfLink() : const CardUnlinked());
  if (!golpoAppPumped) {
    await pumpGolpoApp(
      tester,
      overrides: playerTextOverrides().cast(),
      connectivity: connectivity,
    );
  }
  await ensurePlayerOpen(tester);
  await settleText(tester);
}

/// Lets the reader open and the tab store answer.
Future<void> settleText(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Taps a segment of the switch.
Future<void> tapTab(WidgetTester tester, Key key) async {
  await tester.tap(find.byKey(key));
  await settleText(tester);
}

/// Whether the Text segment is selected, read from the semantics.
String? tabLabel(WidgetTester tester, Key key) {
  final handle = tester.ensureSemantics();
  final label = tester.getSemantics(find.byKey(key)).label;
  handle.dispose();
  return label;
}

/// Whether the reader is the one showing.
bool get readerShowing => find.byType(ReaderView).evaluate().isNotEmpty;

/// The reader's scroll position.
double readerScroll(WidgetTester tester) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byType(ReaderView),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position
    .pixels;

/// The audio backend's calls so far.
int backendCalls() => testPlayer.backend.calls.length;

/// The header: the close control's row.
Finder get playerHeader => find.byKey(playerCloseKey);

Finder get readerBody => find.byType(ReaderScreenBody);

Finder get tabSwitch => find.byKey(playerTabSwitchKey);

/// The reader's colours now, as the reader resolves them.
ReaderTextStyles readerStylesNow(WidgetTester tester) => ReaderTextStyles.of(
  tester.element(find.byType(ReaderView)),
  const ReaderAppearance(typeface: ReaderTypeface.sans),
);
