// Device journey: find the place by listening (locate-by-listening tasks 8.1
// and 8.2, design D11).
//
// Journey "listening" of `make e2e-ios` (docs/device-tests.md):
//
//   make e2e-ios ONLY=listening
//   make e2e-android ONLY=listening
//
// First, everywhere but on an iPhone: the app as it is after the installation.
// Before Android 13 Settings shows no switch, and the Text tab asks nothing.
// From Android 13 the switch is on, and the Text tab puts Golpo's question once
// (design D9g); the answer here is no, the switch is off, and Android was asked
// for nothing. Either way the Text tab has the position button, and a pause asks
// nobody for anything.
//
// Part 1, the listener's way through the app's own screens: the switch in
// Settings, which says that Golpo will ask, Read, yes to Golpo's question, and
// then
//
//   1. a pause listens; the recognition goes on when the book plays on and
//      pauses again, and a seek ends it,
//   2. a pause finds the place, the text goes there, and the sentence is
//      highlighted for 3 seconds,
//   3. the listener scrolls away: a pause moves nothing, play brings the text
//      back at once and highlights the known place without listening (there is
//      no position button),
//   4. a paragraph the listener marked stays, and near it nothing listens.
//
// Real: the whole app in real time, the audio files and SOUND (played by the
// real player at volume zero), the library database, the linked text with its
// conversion and chapter matching, the search, the points and the reader. Not
// real: speech recognition. A fake at the port answers with the words the
// narrator says in the asked seconds of the asked file, so a wrong file or a
// wrong clock gives a wrong place. The cutting of the window is native code
// behind that port and is real in part 2 only. The audiobook is put into the
// library without the importer. The voice in the files is the one of the Mac
// that runs the command; without it they hold silence, and part 2 does not run.
//
// Part 2, on a device only: what the REAL recogniser says it can do, and one
// recognition if it is ready (support/real_recognition.dart). It asks for no
// permission: on Android only the person at the device can give "Golpo test"
// the microphone permission, and with SPEECH_DATA=1 the journey waits for that.
// It loads language data only with SPEECH_DATA=1. The line `real recognition: ...`,
// which the command prints under its result, says whether one ran.
//
// The lines starting with LISTENING say what was seen at each step: places and
// counts, never a recognised word.
//
// The host runs part 1 through `app/test/e2e/` with the fake audio backend.
@Timeout(Duration(seconds: 180))
library;

import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/app.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart';
import 'package:golpo/features/library/delete_book.dart'
    show libraryFileSystemProvider;
import 'package:golpo/features/library/import/watched_folder_hook.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/text/auto_scroll/auto_scroll_providers.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:golpo/features/player/text/chrome/passing_message.dart';
import 'package:golpo/features/player/text/follow_providers.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';
import 'package:golpo/features/player/text/reader/reader_highlight.dart';
import 'package:golpo/features/player/text/reader/reader_marker.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo/features/settings/app_info.dart' show appInfoProvider;
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo/features/settings/listening_section.dart';
import 'package:golpo/features/settings/listening_text.dart'
    show listeningAsksOnce, listeningOffer, listeningTitle;
import 'package:golpo/features/settings/theme_mode_controller.dart';
import 'package:golpo/platform/audio/audio_player_port.dart';
import 'package:golpo/platform/audio/just_audio_backend.dart';
import 'package:golpo/platform/listening/channel_speech_window_recogniser.dart';
import 'package:golpo/platform/listening/speech_window_recogniser_provider.dart';
import 'package:golpo/platform/storage_root.dart';
import 'package:golpo/platform/text_picker/fake_text_file_picker.dart';
import 'package:golpo/platform/text_picker/text_file_picker.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_db_io.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp;

import '../test/support/external_link_launcher_override.dart';
import '../test/support/fake_connectivity_source.dart';
import '../test/support/library_harness.dart';
import '../test/support/reader_highlight_checks.dart';
import '../test/support/shell_harness.dart';
import 'e2e/environment.dart';
import 'support/muted_player.dart';
import 'support/narrated_book.dart';
import 'support/plugin_world.dart' show tapTab, tapWhenStill, until;
import 'support/real_recognition.dart';

const _bookId = 'listening-journey';
const _bookTitle = 'The Island Clock';

/// Longer than the second a pause has to last, and than everything that would
/// follow it.
const _quiet = Duration(seconds: 3);

/// How long a comparison with the highlight is put off, to see that the
/// journey copes with a slow machine. Only test/e2e/listening_journey_late_test.dart
/// sets it. It has to stay below the 3 seconds the highlight lasts.
Duration listeningComparisonDelay = Duration.zero;

void _saw(String what) => debugPrint('LISTENING $what');

/// The host has no phone.
bool get _hasRealRecogniser => onTestCopy;

void main() {
  testWidgets('Android as installed: nothing starts by itself', (tester) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final root = Directory.systemTemp.createTempSync('golpo-no-listening-');
    addTearDown(() => root.deleteSync(recursive: true));
    final journey = _Journey(tester, root, narratedStory(), asShipped: true);
    await journey.open();
    await journey.linkText();
    await journey.switchAsInstalled();
    await journey.read();
    await journey.sayNo();
    await journey.pauseIsLeftAlone();
    await journey.close();
  }, skip: Platform.isIOS);

  testWidgets('a pause finds the place, and play brings the text back', (
    tester,
  ) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final root = Directory.systemTemp.createTempSync('golpo-listening-');
    addTearDown(() => root.deleteSync(recursive: true));
    final journey = _Journey(tester, root, narratedStory());
    await journey.open();
    await journey.linkText();
    await journey.switchBeforeTheQuestion();
    await journey.read();
    await journey.sayYes();
    await journey.playOnKeepsIt();
    await journey.pauseFindsThePlace();
    await journey.playBringsTheTextBack();
    await journey.ownMarkStays();
    await journey.close();
  });

  test('the real recogniser, where there is one', () async {
    if (!_hasRealRecogniser) {
      report('$realRecognitionNotRun, it was not asked: this is no phone');
      return;
    }
    // The adapter answers "device unsupported" also where nobody is on the
    // other side; so first that somebody is.
    expect(
      await const MethodChannel(listeningChannelName)
          .invokeMethod<Object?>('load'),
      isA<Map<Object?, Object?>>(),
      reason: 'the native side answers',
    );
    final folder = Directory.systemTemp.createTempSync('golpo-listening-real-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final story = narratedStory();
    if (!story.every((c) => c.isSpoken)) {
      expect(Platform.isAndroid, isTrue, reason: 'make e2e-ios makes a voice');
      report('$realRecognitionNotRun, the computer of this run has no voice');
      return;
    }
    final recogniser = ChannelSpeechWindowRecogniser(
      onProblem: (problem) => report('app log: $problem'),
    );
    report(
      await tryRealRecognition(
        recogniser,
        facts: recogniser.facts,
        story: story,
        audio: story.first.writeAudio(folder),
        loadData: wantsSpeechData,
        note: report,
        permissionByHand: Platform.isAndroid,
        isInFront: () =>
            WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
      ),
    );
    // Longer than all the limits inside, so that one of those speaks first.
  }, timeout: const Timeout(Duration(minutes: 8)));
}

final class _Journey {
  _Journey(this.tester, this.root, this.story, {this.asShipped = false});

  final WidgetTester tester;
  final Directory root;
  final List<NarratedChapter> story;

  /// The app as Android has it after the installation. Whatever would be asked
  /// of speech recognition is noted.
  final bool asShipped;

  final recogniser = FakeSpeechWindowRecogniser();
  final untouched = _Untouched();
  late final LibraryDatabase database;

  ProviderContainer get container =>
      ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
  PlaybackEngine get engine =>
      container.read(playbackEngineProvider).requireValue;
  PlaybackState get audio => engine.state;

  Future<T> real<T>(Future<T> Function() body) async =>
      (await tester.runAsync(body)) as T;

  /// Whether the paragraph the audio is estimated to be in is on the screen:
  /// the middle of its text is inside the page, not only its row built above
  /// or below it.
  bool get markOnPage {
    final lines = _besideMarker.evaluate();
    if (lines.isEmpty) return false;
    final text = tester.getRect(find.byWidget(lines.first.widget));
    final page = tester.getRect(find.byType(CustomScrollView).first);
    return text.center.dy >= page.top && text.center.dy <= page.bottom;
  }

  /// Waits until the text has brought the place onto the screen (at the latest
  /// with the next sample of the position, so in a second or two), then lets
  /// the scrolling, the ripple and the change of colour end: a picture shows
  /// what the listener is left with.
  Future<void> settled() async {
    await until(
      tester,
      'the estimated paragraph is on the screen',
      () => markOnPage,
      limit: const Duration(seconds: 4),
    );
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(markOnPage, isTrue, reason: 'the mark went off again; $here');
  }

  /// Waits for [done]; a journey that gives up says where it stood.
  Future<void> see(String what, FutureOr<bool> Function() done) async {
    try {
      await until(tester, what, done, limit: const Duration(seconds: 30));
    } on TestFailure {
      _saw('gave up waiting: $what; $here; $behind');
      rethrow;
    }
  }

  /// Runs [action] while the app goes on.
  Future<T> drive<T>(String what, Future<T> Function() action) async {
    T? value;
    Object? error;
    var done = false;
    unawaited(
      action().then<void>(
        (v) {
          value = v;
          done = true;
        },
        onError: (Object e) {
          error = e;
          done = true;
        },
      ),
    );
    await see(what, () => done);
    if (error != null) fail('$what: $error');
    return value as T;
  }

  /// Lets the app go on for [time].
  Future<void> wait(Duration time) async {
    final watch = Stopwatch()..start();
    await until(tester, 'time passes', () => watch.elapsed >= time);
  }

  // ------------------------------------------------------- what is on screen

  /// The paragraph labelled "Audio is about here".
  Finder get _besideMarker => find.descendant(
    of: find.ancestor(
      of: find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == readerMarkerLabel,
      ),
      matching: find.byWidgetPredicate(
        (w) => switch (w.key) {
          ValueKey<String>(:final value) => value.startsWith('reader-block-'),
          _ => false,
        },
      ),
    ),
    matching: find.byType(RichText),
  );

  /// The same as chapter and block of the story, or null.
  (int, int)? get marker {
    final lines = _besideMarker.evaluate();
    if (lines.isEmpty) return null;
    final text = (lines.first.widget as RichText).text.toPlainText();
    for (final chapter in story) {
      final block = chapter.blocks.indexWhere(text.startsWith);
      if (block >= 0) return (chapter.index, block);
    }
    return null;
  }

  /// Where the narrator is.
  (int, int) get narrator {
    final chapter = audio.chapterIndex!;
    return (chapter, story[chapter].blockAt(audio.positionInChapter));
  }

  /// The message that goes by itself, or null.
  String? get message {
    final found = find
        .descendant(
          of: find.byKey(passingMessageKey),
          matching: find.byType(Text),
        )
        .evaluate();
    return found.isEmpty ? null : (found.single.widget as Text).data;
  }

  String get here =>
      'marker at $marker, '
      'message ${message == null ? 'none' : '"$message"'}, '
      '${recogniser.requests.length} recognitions';

  /// What stands behind the screen, for a journey that gave up: the marker is
  /// drawn only while its paragraph is in view, so "none" can mean that there
  /// is no estimate, or that the text did not go to it.
  String get behind {
    try {
      final playback = container.read(autoScrollPlaybackProvider(_bookId));
      final follow = container
          .read(textFollowControllerProvider(_bookId))
          .state;
      final readers = find.byType(ReaderView).evaluate();
      final at = readers.isEmpty
          ? null
          : (readers.first.widget as ReaderView)
                .controller
                ?.markerListenable
                .value;
      return 'audio ${audio.status.name} at ${audio.positionInChapter.inMilliseconds} ms '
          'of ${audio.chapterDuration.inMilliseconds} ms of chapter '
          '${audio.chapterIndex}, the text sees $playback, following '
          '${follow.following ? 'on' : 'off'} in audio chapter '
          '${follow.audioChapter}${follow.jumpPending ? ', a jump waits' : ''}, '
          'estimate ${at == null ? 'none' : 'at (${at.chapter}, ${at.block})'}';
    } on Object catch (e) {
      return 'more is not known (${e.runtimeType})';
    }
  }

  Future<List<TextCorrectionPoint>> heardPoints(int chapter) =>
      real(() => HeardPointStore(database).pointsFor(_bookId, chapter));
  Future<List<TextCorrectionPoint>> ownPoints(int chapter) =>
      real(() => CorrectionPointStore(database).pointsFor(_bookId, chapter));

  // ----------------------------------------------------------------- actions

  Future<void> tap(String what, Key key) =>
      tapWhenStill(tester, what, find.byKey(key));

  /// Goes to paragraph [block] of [chapter]; the narrator is then inside it.
  Future<void> goTo(int chapter, int block) async {
    final inside = story[chapter].inside(block);
    final before = story
        .take(chapter)
        .fold(Duration.zero, (sum, c) => sum + c.length);
    await drive('the audio moves', () => engine.seek(before + inside));
    await see(
      'the audio is in paragraph $block',
      () =>
          audio.chapterIndex == chapter &&
          (audio.positionInChapter - inside).abs() <
              const Duration(milliseconds: 500),
    );
  }

  /// Plays [time] of audio.
  Future<void> play([Duration time = const Duration(milliseconds: 500)]) async {
    final from = audio.position;
    await tap('the play button', playerPlayPauseKey);
    await see(
      'the audio plays',
      () => audio.isPlaying && audio.position >= from + time,
    );
    expect(audio.error, isNull);
  }

  /// The same while the phone is hot, so that Golpo does not listen to it.
  Future<void> playUnheard() async {
    recogniser.loadNow = const DeviceLoad(hot: true);
    await play();
    await wait(_quiet);
    recogniser.loadNow = const DeviceLoad();
  }

  /// Whether the text follows the audio.
  bool get following =>
      container.read(textFollowControllerProvider(_bookId)).state.following;

  /// The sentence of the place the audio had reached when the highlight
  /// appeared is highlighted, for 3 seconds. The book plays on meanwhile, so
  /// on a slow machine the narrator may be further when this looks: the
  /// sentence has to be in a paragraph the narrator was in at some moment
  /// from [since], the position of the audio when the wait began (before the
  /// tap that makes the highlight come), to the comparison; in no other.
  Future<String> seeHighlight(String name, {required Duration since}) async {
    await see('the highlight', () => markedText(tester) != null);
    final shown = Stopwatch()..start();
    if (listeningComparisonDelay > Duration.zero) {
      await wait(listeningComparisonDelay);
    }
    final sentence = markedText(tester)!;
    final until = audio.position;
    final possible = narratorsBetween(story, since, until);
    final inThem = [
      for (final (chapter, block) in possible)
        if (story[chapter].blocks[block].contains(sentence)) (chapter, block),
    ];
    expect(
      inThem,
      isNotEmpty,
      reason:
          '"$sentence" is in none of the paragraphs the narrator was in '
          'from ${since.inMilliseconds} to ${until.inMilliseconds} ms: '
          '$possible',
    );
    expect(markOnPage, isTrue);
    await picture(name);
    await see('the highlight goes', () => markedText(tester) == null);
    shown.stop();
    expect(
      shown.elapsed,
      greaterThan(readerHighlightTime - const Duration(milliseconds: 500)),
    );
    return '${countWords(sentence)} words highlighted for '
        '${shown.elapsedMilliseconds} ms, the narrator in ${possible.length} '
        'paragraphs while it was waited for';
  }

  Future<void> pause() async {
    await tap('the pause button', playerPlayPauseKey);
    await see(
      'the audio is paused',
      () => audio.status == PlaybackStatus.paused,
    );
  }

  SpeechWindowResult hear(SpeechWindowRequest request) => SpeechWindowWords(
    story
        .firstWhere((c) => request.location.endsWith('/${c.fileName}'))
        .heard(request.start, request.end),
  );

  /// The last recognition was for the 15 seconds before the pause, in the file
  /// that plays.
  void expectAskedForHere() {
    final request = recogniser.requests.last;
    expect(request.location, endsWith(story[audio.chapterIndex!].fileName));
    expect(request.duration, SpeechWindowRequest.usualLength);
    expect(
      (request.end - audio.positionInChapter).inMilliseconds.abs(),
      lessThan(500),
    );
  }

  // ------------------------------------------------------------------- steps

  Future<void> open() async {
    recogniser.answer = hear;
    final folder = Directory(
      '${root.path}/${ImportLayout.bookDirectory(_bookId).value}',
    )..createSync(recursive: true);
    final files = [for (final c in story) c.writeAudio(folder)];
    final text = File('${root.path}/story.txt')
      ..writeAsBytesSync(storyFile.readAsBytesSync());

    database = await real(() async {
      final registry = ProviderContainer();
      final features = registry.read(libraryFeatureRegistryProvider);
      registry.dispose();
      final db = openLibraryDatabase(
        '${root.path}/${AppStorageRoot.databaseFileName}',
        features: features,
        executor: NativeDatabase.new,
      );
      var start = Duration.zero;
      await DriftLibraryRepository(db, features: features).createBook(
        NewBook(
          id: _bookId,
          title: _bookTitle,
          files: [
            for (final c in story)
              NewBookFile(
                relativePath: c.fileName,
                durationMs: c.length.inMilliseconds,
              ),
          ],
          chapters: [
            for (final c in story)
              NewBookChapter(
                title: c.title,
                startMs: start.inMilliseconds,
                endMs: (start += c.length).inMilliseconds,
              ),
          ],
        ),
      );
      return db;
    });

    // Sound: the real player on the device, the fake one in real time on the
    // host, where there is no player.
    final AudioBackend backend = onTestCopy
        ? JustAudioBackend(
            createPlayer: () =>
                MutedPlayer(JustAudioPlayerPort(android: Platform.isAndroid)),
            configureSession: () async {},
          )
        : FakeAudioBackend(
            const SystemClock(),
            durations: {
              for (final (i, f) in files.indexed) f.path: story[i].length,
            },
          );
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          themeModeStoreProvider.overrideWithValue(themeStore()),
          appInfoProvider.overrideWithValue(testAppInfo),
          quietConnectivityOverride(),
          quietExternalLinkLauncherOverride(),
          ...libraryOverrides(
            database: libraryDatabaseProvider.overrideWith(
              (ref) async => database,
            ),
            storagePath: root.path,
          ).where(
            (o) =>
                o.origin != libraryFileSystemProvider &&
                o.origin != audioBackendProvider &&
                o.origin != playbackClockProvider,
          ),
          libraryFileSystemProvider.overrideWithValue(
            const IoImportFileSystem(),
          ),
          audioBackendProvider.overrideWith((ref) {
            ref.onDispose(() => unawaited(backend.dispose()));
            return backend;
          }),
          audioSessionPortProvider.overrideWithValue(null),
          mediaSessionConnectorProvider.overrideWithValue((_) async => null),
          notificationPermissionAskProvider.overrideWithValue(() async {}),
          textFilePickerProvider.overrideWithValue(
            FakeTextFilePicker(
              PickedTextFile(
                name: 'story.txt',
                sizeBytes: text.lengthSync(),
                path: text.path,
              ),
            ),
          ),
          companionTextOptionsProvider.overrideWithValue(
            CompanionTextOptions(freeSpaceBytes: () async => null),
          ),
          if (asShipped) ...[
            // The host stands in for a tablet.
            if (!Platform.isAndroid) ...[
              watchedFolderPlatformProvider.overrideWithValue(
                WatchedFolderPlatform.android,
              ),
              listeningOfferedProvider.overrideWith((ref) async => true),
            ],
            speechWindowRecogniserProvider.overrideWithValue(untouched),
          ] else ...[
            // The host has no switch by itself, and an old Android neither.
            if (!Platform.isIOS)
              listeningSwitchShownProvider.overrideWithValue(true),
            speechWindowRecogniserProvider.overrideWithValue(recogniser),
          ],
        ],
        child: const GolpoApp(),
      ),
    );
    await see(
      'the audiobook in the library',
      () => find.text(_bookTitle).evaluate().isNotEmpty,
    );
  }

  Future<void> linkText() async {
    final card = container.read(companionTextCardPortProvider);
    final linked = card.watch(_bookId).firstWhere((s) => s is CardLinked);
    expect(
      await drive('the text is added', () => card.addFile(_bookId)),
      CardActionResult.done,
    );
    await drive('the text is linked', () => linked);
    final kind = story.first.isSpoken ? 'a voice' : 'silence';
    _saw('book: ${story.length} chapters of $kind, text linked');
  }

  /// Nobody was asked yet: the switch is on and says that Golpo will ask.
  Future<void> switchBeforeTheQuestion() async {
    await tapTab(tester, 'Settings');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(listeningSwitchKey),
      200,
      scrollable: _settingsPage,
    );
    await see(
      'the switch says that Golpo will ask',
      () => find.text(listeningAsksOnce).evaluate().isNotEmpty,
    );
    expect(container.read(listeningSwitchProvider).value?.shownOn, isTrue);
    expect(
      container.read(listeningEnabledProvider),
      isFalse,
      reason: 'nothing listens before the answer',
    );
    await picture('switch');
    _saw('switch: on, Golpo has not asked yet');
  }

  Future<void> _question() => see(
    "Golpo's question",
    () => find.text(listeningOffer).evaluate().isNotEmpty,
  );

  Future<void> _asksNoMore() => see(
    'the question goes',
    () => find.byKey(listeningQuestionKey).evaluate().isEmpty,
  );

  /// The answer that lets Golpo listen.
  Future<void> sayYes() async {
    await _question();
    await picture('question');
    await tap('Turn on', listeningOfferYesKey);
    await see(
      'listening is on',
      () => container.read(listeningEnabledProvider),
    );
    await _asksNoMore();
    await see(
      'the position button goes',
      () => find.byKey(followIndicatorKey).evaluate().isEmpty,
    );
    expect(recogniser.prepared, isEmpty, reason: 'nothing had to be loaded');
    await wait(_quiet);
    expect(recogniser.requests, isEmpty, reason: 'nothing was played yet');
    _saw('question: yes; $here');
  }

  /// The other answer: Android is asked for nothing. Before Android 13 there is
  /// no question at all.
  Future<void> sayNo() async {
    if (!_offered) {
      await wait(_quiet);
      expect(find.byKey(listeningQuestionKey), findsNothing);
      _saw('question: none here');
      return;
    }
    await _question();
    // Without an answer nothing listens, and Android is asked for nothing.
    await play();
    await wait(_quiet);
    await pause();
    await wait(_quiet);
    await _question();
    expect(container.read(listeningEnabledProvider), isFalse);
    expect(untouched.asked, isEmpty);
    expect(await heardPoints(0), isEmpty);
    _saw('question: no answer, play and pause asked for nothing');
    await tap('Not now', listeningOfferNoKey);
    await _asksNoMore();
    await see('its message goes', () => message == null);
    expect(container.read(listeningSwitchProvider).value?.shownOn, isFalse);
    expect(untouched.asked, isEmpty);
    _saw('question: no, the switch is off');
  }

  /// The page itself: on a wide display the tabs at the side scroll too.
  Finder get _settingsPage {
    double area(Element e) => e.size!.width * e.size!.height;
    final page = find
        .byType(Scrollable)
        .hitTestable()
        .evaluate()
        .reduce((a, b) => area(b) > area(a) ? b : a);
    return find.byElementPredicate((e) => identical(e, page));
  }

  late final bool _offered;

  /// Settings from its top to its end: the switch is on, or nowhere where
  /// Android is too old.
  Future<void> switchAsInstalled() async {
    final offered = _offered =
        !Platform.isAndroid || await real(listeningOffered);
    await tapTab(tester, 'Settings');
    await tester.pumpAndSettle();
    final page = _settingsPage;
    ScrollPosition at() => tester.state<ScrollableState>(page).position;
    var screens = 0;
    var seen = false;
    while (true) {
      screens++;
      if (find.byKey(listeningSwitchKey).evaluate().isNotEmpty) {
        seen = true;
        expect(container.read(listeningSwitchProvider).value?.shownOn, isTrue);
      }
      if (!offered) expect(find.text(listeningTitle), findsNothing);
      if (at().extentAfter <= 0) break;
      await tester.drag(page, Offset(0, -at().viewportDimension / 2));
      await tester.pumpAndSettle();
      expect(screens, lessThan(100), reason: 'Settings has an end');
    }
    expect(seen, offered, reason: 'the switch is there from Android 13');
    expect(container.read(listeningEnabledProvider), isFalse);
    await picture('as-installed');
    _saw(
      'as installed: ${offered ? 'the switch is on' : 'no switch'}, '
      'Settings seen to its end, $screens screens',
    );
  }

  /// A pause where Golpo would listen with the switch on changes nothing and asks nobody.
  Future<void> pauseIsLeftAlone() async {
    await goTo(0, 4);
    await play();
    await pause();
    await wait(_quiet);
    expect(find.byKey(listeningBarKey), findsNothing);
    expect(find.byKey(followIndicatorKey), findsOneWidget);
    expect(markedText(tester), isNull);
    expect(message, isNull);
    expect(await heardPoints(0), isEmpty);
    expect(untouched.asked, isEmpty);
    expect(marker, isNot(narrator), reason: 'the estimate is as it was');
    _saw('left alone: a pause asked for nothing; $here');
  }

  Future<void> read() async {
    await tapTab(tester, 'Library');
    final row = find.ancestor(
      of: find.text(_bookTitle),
      matching: find.byType(BookRow),
    );
    await see('the library row', () => row.evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Actions for $_bookTitle'));
    await tester.pumpAndSettle();
    await tap('the details', rowDetailsKey);
    final matched = find.textContaining('audio chapters matched');
    await see('the matches', () => matched.evaluate().isNotEmpty);
    expect(
      tester.widget<Text>(matched).data,
      '${story.length} of ${story.length} audio chapters matched',
    );
    await tap('Read', companionReadKey);
    await see(
      'the Text tab',
      () =>
          marker != null &&
          find.byKey(followIndicatorKey).evaluate().isNotEmpty,
    );
    // Resuming would play a few seconds again and blur every place below.
    await drive(
      'the smart rewind is off',
      () => engine.setSmartRewind(
        SmartRewindPolicy.standard().withEnabled(false),
      ),
    );
    await wait(_quiet);
    expect(recogniser.requests, isEmpty, reason: 'nothing was played yet');
    _saw('reading: $here');
  }

  /// 1. Playing on keeps what a pause started, and a seek ends it.
  Future<void> playOnKeepsIt() async {
    await goTo(0, 2);
    await playUnheard();
    recogniser.answer = null; // Takes as long as it likes.
    await pause();
    await see('a recognition runs', () => recogniser.isRunning);
    expect(message, isNull, reason: 'it says nothing');
    await play();
    await pause();
    await wait(const Duration(seconds: 2));
    expect(recogniser.isRunning, isTrue, reason: 'its seconds are still true');
    expect(recogniser.requests, hasLength(1), reason: 'none beside it');
    await goTo(0, 4);
    await see('it is cancelled', () => recogniser.cancelled == 1);
    recogniser.answer = hear;
    expect(await heardPoints(0), isEmpty);
    _saw('goes on: with play and pause, ended by a seek; $here');
  }

  /// 2. A pause finds the place.
  Future<void> pauseFindsThePlace() async {
    await playUnheard();
    final asked = recogniser.requests.length;
    // The row of the mark may not be built yet, right after a seek.
    await see('the mark of the estimate', () => marker != null);
    final estimate = marker;
    expect(
      estimate,
      isNot(narrator),
      reason: 'the silence at the start leads the estimate astray',
    );
    final since = audio.position;
    await pause();
    await see('the place', () async => (await heardPoints(0)).isNotEmpty);
    expect(message, isNull, reason: 'it says nothing');
    expect(recogniser.requests, hasLength(asked + 1));
    expectAskedForHere();
    await see('the text goes to the place', () => marker == narrator);
    final point = (await heardPoints(0)).single;
    expect(point.textBlock, narrator.$2);
    expect(find.byKey(listeningBarKey), findsNothing, reason: 'no Undo');
    final highlighted = await seeHighlight('found', since: since);
    await settled();
    expect(markedText(tester), isNull, reason: 'once for each pause');
    _saw(
      'found: from paragraph ${estimate?.$2} to ${narrator.$2} at word '
      '${point.wordOffset}, ${point.audioMs} ms, $highlighted; $here',
    );
  }

  /// 3. Play in place of the position button.
  Future<void> playBringsTheTextBack() async {
    final asked = recogniser.requests.length;
    await play();
    for (var i = 0; i < 6 && (markOnPage || following); i++) {
      final page = find.byType(CustomScrollView).first;
      await tester.drag(page, Offset(0, -tester.getSize(page).height * 0.6));
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(following, isFalse);
    expect(markOnPage, isFalse, reason: 'scrolled away; $here');
    await pause();
    await wait(_quiet);
    expect(following, isFalse);
    expect(markOnPage, isFalse, reason: 'a pause moves nothing; $here');
    expect(markedText(tester), isNull);
    final since = audio.position;
    await play();
    await see('the text comes back', () => markOnPage && following);
    final highlighted = await seeHighlight('back', since: since);
    expect(find.byKey(followIndicatorKey), findsNothing);
    expect(recogniser.requests, hasLength(asked), reason: 'known already');
    await pause();
    await wait(_quiet);
    _saw('back: by play, $highlighted; $here');
  }

  /// 4. What the listener marked wins.
  Future<void> ownMarkStays() async {
    await goTo(1, 3);
    await see(
      'the text follows into chapter 2',
      () => marker != null && marker!.$1 == 1 && marker != narrator,
    );
    final asked = recogniser.requests.length;
    // "I'm hearing this" on a paragraph the narrator has not reached.
    final marked = marker!;
    expect(marked.$2, greaterThan(narrator.$2));
    await tapWhenStill(tester, 'the paragraph', _besideMarker.first);
    await tap("I'm hearing this", readerHearingThisKey);
    await see('the mark', () async => (await ownPoints(1)).length == 1);
    final own = (await ownPoints(1)).single;
    expect(own.textBlock, marked.$2);

    await play(const Duration(seconds: 2));
    await pause();
    await wait(_quiet);
    expect(
      recogniser.requests,
      hasLength(asked),
      reason: 'near a mark it does not listen',
    );
    expect(await heardPoints(1), isEmpty);
    expect(await ownPoints(1), [own]);
    await picture('own-mark');
    _saw('own mark: $here');
  }

  Future<void> close() async {
    expect(audio.error, isNull);
    final texts = container.read(companionTextCompositionProvider).value;
    if (texts != null) await drive('the texts are closed', texts.dispose);
    await tester.pumpWidget(const SizedBox.shrink());
    await wait(const Duration(seconds: 1));
    await real(database.close);
  }
}

/// Speech recognition nobody may ask for anything but what it can do, which
/// Settings does.
final class _Untouched implements SpeechWindowRecogniser {
  final asked = <String>[];

  @override
  Future<SpeechSupport> support(String language) async =>
      SpeechSupport.needsPermission;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    asked.add('${invocation.memberName}');
    throw UnsupportedError('${invocation.memberName}');
  }
}
