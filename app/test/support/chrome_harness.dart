// A composed reader on screen over fakes, for the chrome tests (task 2.14)
// and their BDD steps.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/player/text/auto_scroll/auto_scroll_providers.dart';
import 'package:golpo/features/player/text/chrome/reader_chrome_providers.dart';
import 'package:golpo/features/player/text/chrome/reader_screen_body.dart';
import 'package:golpo/features/player/text/chrome/reader_top_row.dart';
import 'package:golpo/features/player/text/follow_providers.dart';
import 'package:golpo/features/player/text/reader/reader_source.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo/features/player/text/reader_appearance_providers.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo/platform/external_links/external_link_providers.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../features/player/text/reader_fixtures.dart';
import '../theme/font_loader.dart';

const chromeBook = 'book-1';
const chromeLink = ReaderLink(textId: 'text-1', title: 'The Book');

/// Chapters named "Title 0", "Title 1" ... of [blocks] paragraphs each.
List<TextChapter> titledChapters(int count, {int blocks = 8}) => [
  for (var c = 0; c < count; c++) plainChapter(c, blocks, title: 'Title $c'),
];

final class FakeReaderSession implements ReaderPositionSession {
  final updates = <TextLocation>[];
  final flushes = <ReadingSaveTrigger>[];
  bool closed = false;

  @override
  void update(TextLocation location) => updates.add(location);

  @override
  Future<void> flush(ReadingSaveTrigger trigger) async => flushes.add(trigger);

  @override
  Future<void> close() async => closed = true;
}

final class FakeReaderPositions implements ReaderPositions {
  TextLocation restoredAt = TextLocation.start;
  final sessions = <FakeReaderSession>[];

  /// What was saved while free (the stored mark), and every write of it.
  bool freeMark = false;
  final freeWrites = <bool>[];

  @override
  Future<bool> savedWhileFree(String bookId) async => freeMark;

  @override
  Future<void> setSavedWhileFree(String bookId, {required bool free}) async {
    freeMark = free;
    freeWrites.add(free);
  }

  @override
  Future<TextLocation> restore(
    String bookId,
    String textId,
    ReaderTextSource source,
  ) async => restoredAt;

  @override
  ReaderPositionSession session(
    String bookId,
    String textId,
    TextLocation restored,
  ) {
    final session = FakeReaderSession();
    sessions.add(session);
    return session;
  }
}

final class FakeCardPort implements CompanionTextCardPort {
  CompanionCardState state = const CardUnlinked();
  int fixes = 0;

  @override
  Stream<CompanionCardState> watch(String bookId) => Stream.value(state);

  @override
  Future<CardActionResult> fixMissingFile(String bookId) async {
    fixes++;
    return CardActionResult.done;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

/// One composed reader on screen over fakes.
final class ChromeRig {
  ChromeRig(
    this.source, {
    this.link = chromeLink,
    this.dark = true,
    this.size = const Size(360, 640),
    this.textScale = 1,
    this.textScaler,
    this.overrides = const [],
    this.listening = false,
    this.textShown,
    this.frame,
    this.appearance,
  });

  /// What the reader's appearance setting streams (a font size change while
  /// it is open); a fixed sans appearance when null.
  final Stream<ReaderAppearance>? appearance;

  /// Wraps the reader in other widgets (the layout tests' mock of a reader
  /// that takes more of the player than the cover's area).
  final Widget Function(Widget reader)? frame;

  /// The follow providers' overrides of a follow mode test; when given, they
  /// replace the default ones (no matches known, nothing playing).
  final List<dynamic> overrides;

  /// Whether [overrides] decide about "Find the place by listening"; it is off
  /// otherwise.
  final bool listening;

  /// Whether the Text tab shows; the reader is told through it.
  final ValueNotifier<bool>? textShown;

  final FakeReaderSource source;
  final ReaderLink? link;
  final bool dark;
  final Size size;
  final double textScale;

  /// A text scaler that replaces the linear [textScale] (Android's own, say).
  final TextScaler? textScaler;

  /// The system text scale now; a test changes it while the reader is open.
  late final ValueNotifier<double> textScaleNotifier = ValueNotifier(textScale);

  /// True while the player is closed, in an app that goes on.
  final closed = ValueNotifier(false);

  final positions = FakeReaderPositions();
  final card = FakeCardPort();
  final said = <String>[];
  final launcher = RecordingLauncher();
  int opens = 0;

  /// What opening gives; defaults to the source.
  Future<ReaderOpenOutcome> Function(void Function(double?) progress)? openWith;

  ReaderController? get controller => _controller;
  ReaderController? _controller;

  Future<void> pump(WidgetTester tester) async {
    await ensureGolpoFonts();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<dynamic>(
      SystemChannels.accessibility,
      (message) async {
        final map = message as Map<Object?, Object?>;
        if (map['type'] == 'announce') {
          said.add(
            (map['data']! as Map<Object?, Object?>)['message']! as String,
          );
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockDecodedMessageHandler<dynamic>(
            SystemChannels.accessibility,
            null,
          ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          readerLinkProvider.overrideWith((ref, id) => Stream.value(link)),
          readerOpenFactoryProvider.overrideWith(
            (ref) async =>
                (textId) => (void Function(double?) progress) {
                  opens++;
                  return openWith?.call(progress) ??
                      Future.value(ReaderOpened(source));
                },
          ),
          readerPositionsProvider.overrideWith((ref) async => positions),
          if (!listening) listeningEnabledProvider.overrideWithValue(false),
          if (overrides.isEmpty) ...[
            followMatchesProvider.overrideWith(
              (ref, id) => const Stream<FollowMatches>.empty(),
            ),
            followAudioChapterProvider.overrideWith((ref, id) => null),
            // Nothing plays here unless a test says so (the real engine is
            // not built under the reader).
            autoScrollPlaybackProvider.overrideWith((ref, id) => null),
          ],
          readerAppearanceProvider.overrideWith(
            (ref) =>
                appearance ??
                Stream.value(
                  const ReaderAppearance(typeface: ReaderTypeface.sans),
                ),
          ),
          companionTextCardPortProvider.overrideWithValue(card),
          externalLinkLauncherProvider.overrideWithValue(launcher),
          ...overrides.cast(),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: dark ? GolpoTheme.dark() : GolpoTheme.light(),
          builder: (context, child) => ValueListenableBuilder<double>(
            valueListenable: textScaleNotifier,
            child: child,
            builder: (context, scale, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: textScaler ?? TextScaler.linear(scale)),
              child: child!,
            ),
          ),
          home: Scaffold(
            body: _framed(
              textShown == null
                  ? const ReaderScreenBody(bookId: chromeBook)
                  : ValueListenableBuilder<bool>(
                      valueListenable: textShown!,
                      builder: (_, shown, _) => ReaderScreenBody(
                        bookId: chromeBook,
                        textShown: shown,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    final view = find.byType(ReaderView);
    if (view.evaluate().isNotEmpty) {
      _controller = tester.widget<ReaderView>(view).controller;
    }
  }

  Widget _framed(Widget reader) => ValueListenableBuilder<bool>(
    valueListenable: closed,
    child: frame?.call(reader) ?? reader,
    builder: (_, closed, reader) => closed ? const SizedBox() : reader!,
  );

  /// Closes the reader, as with the player, and opens it again.
  Future<void> reopen(WidgetTester tester) async {
    closed.value = true;
    await settle(tester);
    closed.value = false;
    await settle(tester);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> openContents(WidgetTester tester) async {
    await tester.tap(find.byKey(readerContentsButtonKey));
    await settle(tester);
  }
}

/// The composed reader of the running BDD scenario.
class ChromeScenario {
  ChromeRig? rig;

  ChromeRig get open => rig!;
}

ChromeScenario? _scenario;

/// The scenario of this test (a fresh one per test).
ChromeScenario get chromeScenario {
  if (_scenario == null) {
    addTearDown(() => _scenario = null);
  }
  return _scenario ??= ChromeScenario();
}

/// Opens the composed reader on [chapters].
Future<ChromeRig> openChrome(
  WidgetTester tester,
  List<TextChapter> chapters,
) async {
  final rig = ChromeRig(FakeReaderSource(chapters));
  chromeScenario.rig = rig;
  await rig.pump(tester);
  return rig;
}
