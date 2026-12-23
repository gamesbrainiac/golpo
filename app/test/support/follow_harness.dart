// A composed reader with follow mode on fakes: a playing chapter and matches
// the test drives (task 3.11), for the follow tests and their BDD steps.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:golpo/features/player/text/chrome/listen_from_chapter.dart';
import 'package:golpo/features/player/text/chrome/reader_screen_body.dart';
import 'package:golpo/features/player/text/follow_providers.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo_core/golpo_core.dart';

import '../features/player/text/reader_fixtures.dart';
import 'chrome_harness.dart';

final _audioProvider = NotifierProvider<_Audio, int?>(_Audio.new);

int _initialAudio = 0;

class _Audio extends Notifier<int?> {
  @override
  int? build() => _initialAudio;

  // ignore: use_setters_to_change_properties
  void set(int? value) => state = value;
}

/// A [ListenFromPort] that records the calls the follow actions make: only
/// chapter navigation exists on it, so no position seek can happen.
final class FakeListenFromPort implements ListenFromPort {
  FakeListenFromPort({this.bookId = chromeBook, this.chapters = 6});

  final String? bookId;
  final int chapters;

  /// Called with the index after a chapter seek (the rig moves the audio).
  void Function(int index)? onSeek;

  /// Every `seekToChapter` index.
  final chapterSeeks = <int>[];

  @override
  Future<String?> loadedBookId() async => bookId;

  @override
  Future<String?> seekToChapter(int index) async {
    chapterSeeks.add(index);
    onSeek?.call(index);
    return 'Chapter ${index + 1} of $chapters, Audio $index';
  }
}

/// A reader over fakes with a playing chapter and matches the test drives.
final class FollowRig {
  FollowRig({
    int chapters = 6,
    List<int?>? matches,
    bool dark = true,
    Size size = const Size(360, 640),
    double textScale = 1,
    bool shown = true,
    int audio = 0,
    this.engineBook = chromeBook,
  }) : initialAudio = audio,
       matchList = matches ?? List<int?>.generate(chapters, (i) => i),
       shownNotifier = ValueNotifier(shown),
       source = FakeReaderSource(titledChapters(chapters, blocks: 40)) {
    engine = FakeListenFromPort(chapters: matchList.length, bookId: engineBook);
    rig = ChromeRig(
      source,
      dark: dark,
      size: size,
      textScale: textScale,
      textShown: shownNotifier,
      overrides: [
        listenFromPortProvider.overrideWithValue(engine),
        followAudioChapterProvider.overrideWith(
          (ref, id) => ref.watch(_audioProvider),
        ),
        followMatchesProvider.overrideWith((ref, id) async* {
          yield FollowMatches(matchList);
          yield* _matches.stream;
        }),
      ],
    );
  }

  final int initialAudio;
  final String engineBook;
  late final FakeListenFromPort engine;

  /// The reader's place when a scenario step noted it.
  TextLocation? marked;

  /// Leaves follow mode and shows text chapter [index] by hand, as the user
  /// does with the contents.
  Future<void> readChapter(WidgetTester tester, int index) async {
    await userDrag(tester);
    await controller.jumpTo(TextLocation(chapterIndex: index));
    await settle(tester);
  }

  final List<int?> matchList;
  final ValueNotifier<bool> shownNotifier;
  final FakeReaderSource source;
  late final ChromeRig rig;
  final _matches = StreamController<FollowMatches>.broadcast();

  ProviderContainer? _container;

  ProviderContainer get container => _container!;

  Future<void> pump(WidgetTester tester) async {
    _initialAudio = initialAudio;
    engine.onSeek = audio;
    await rig.pump(tester);
    _container = ProviderScope.containerOf(
      tester.element(find.byType(ReaderScreenBody)),
    );
    addTearDown(_matches.close);
  }

  void audio(int? chapter) =>
      container.read(_audioProvider.notifier).set(chapter);

  /// The visible text of the strip's note, or null.
  String? noAudioNote(WidgetTester tester) {
    final note = find.byKey(noAudioNoteKey);
    if (note.evaluate().isEmpty) return null;
    return tester
        .widget<Text>(find.descendant(of: note, matching: find.byType(Text)))
        .data;
  }

  void matches(List<int?> next) => _matches.add(FollowMatches(next));

  ReaderController get controller => rig.controller!;

  Future<void> settle(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 400));
    await rig.settle(tester);
    await tester.pump(const Duration(seconds: 1));
  }

  String title(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(readerChapterTitleKey)).data!;

  Future<void> userDrag(WidgetTester tester) async {
    await tester.drag(
      find.byType(CustomScrollView),
      const Offset(0, -200),
      warnIfMissed: false,
    );
    await rig.settle(tester);
  }
}

/// The visible text of the follow indicator.
String followIndicatorText(WidgetTester tester) => tester
    .widget<Text>(
      find.descendant(
        of: find.byKey(followIndicatorKey),
        matching: find.byType(Text),
      ),
    )
    .textSpan!
    .toPlainText();

/// The follow rig of the running BDD scenario.
FollowRig? _scenario;

FollowRig get followScenario => _scenario!;

/// The follow rig of the running BDD scenario, or null when none is open.
FollowRig? get followScenarioOrNull => _scenario;

/// Opens a follow rig for the running scenario.
Future<FollowRig> openFollow(
  WidgetTester tester, {
  int chapters = 6,
  int audio = 0,
  List<int?>? matches,
}) async {
  final rig = FollowRig(chapters: chapters, audio: audio, matches: matches);
  _scenario = rig;
  addTearDown(() => _scenario = null);
  await rig.pump(tester);
  await rig.settle(tester);
  return rig;
}

/// The text chapter (zero-based) that has no audio chapter in
/// [openUnmatchedTextChapter].
const int unmatchedTextChapter = 4;

/// Opens a reader whose text chapter [unmatchedTextChapter] has no audio
/// match, and shows that chapter the way the user gets there by hand.
Future<FollowRig> openUnmatchedTextChapter(WidgetTester tester) async {
  final f = await openFollow(tester, matches: [0, 1, 2, 3, null, 5], audio: 1);
  await f.readChapter(tester, unmatchedTextChapter);
  return f;
}
