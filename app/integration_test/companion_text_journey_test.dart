// Device journey: find a text, link it to an audiobook, read along
// (add-companion-texts tasks 5.1 and 5.2;
// features/companion-texts/journey.feature).
//
// Through the app's own screens: type "dracula" in Search, tap the result of
// Project Gutenberg, choose the audiobook, wait until the text is linked, open
// the book's details, tap Read, play into the next chapter, pick chapter 10 in
// the text's contents and tap "Listen from this chapter".
//
// Real on the device: the whole app in real time on the real display, the
// bundled Gutenberg plugin in the native sandbox with its frozen index, the
// download manager with the Dart transfer engine and the production connection
// policy (HTTPS on 443, allowlist, redirect, address and certificate checks),
// the check and conversion of the EPUB, the chapter matcher, the reader, the
// library database and SOUND: 27 files played by the real just_audio player,
// at volume zero whatever the app asks.
//
// Not real:
//  - www.gutenberg.org: an HTTPS server inside this process answers in its
//    place, with the redirect recorded in the plugin's FILE-HOSTS.md. Nothing
//    is ever asked of Project Gutenberg;
//  - the EPUB is not a recording: it has the novel's 27 chapters and headings
//    and made-up text (make-dracula-shortened.mjs, next to the file);
//  - the audiobook: 27 silent files of a few seconds, put into the library
//    without the importer (the `playback` journey imports);
//  - the background engine, audio focus, the media notification and
//    connectivity, as in search_download_play_test.dart.
//
// The lines starting with JOURNEY say what was seen at each step; the feature
// file's steps read them (tools/test/steps/companion-text-journey.steps.js).
//
// On the host it runs through `app/test/e2e/` with the fake audio backend.
@Timeout(Duration(seconds: 180))
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/app.dart';
import 'package:golpo/features/companion_text/choose/choose_audiobook_sheet.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart';
import 'package:golpo/features/downloads/downloads_composition.dart';
import 'package:golpo/features/downloads/transfer_engine_selection.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:golpo/features/player/text/chrome/listen_from_chapter.dart';
import 'package:golpo/features/player/text/chrome/reader_contents_sheet.dart';
import 'package:golpo/features/player/text/chrome/reader_top_row.dart';
import 'package:golpo/features/player/text/reader/reader_marker.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/features/search/search_results.dart';
import 'package:golpo/features/search/search_screen.dart';
import 'package:golpo/features/settings/app_info.dart' show appInfoProvider;
import 'package:golpo/features/settings/listening_controller.dart'
    show listeningSwitchShownProvider;
import 'package:golpo/features/settings/theme_mode_controller.dart';
import 'package:golpo/features/updates/update_providers.dart'
    show updateReleasesRepoProvider;
import 'package:golpo/platform/audio/audio_player_port.dart';
import 'package:golpo/platform/audio/just_audio_backend.dart';
import 'package:golpo/platform/storage_root.dart';
import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:golpo_plugin_host/testing.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp;

import '../test/support/external_link_launcher_override.dart';
import '../test/support/fake_connectivity_source.dart';
import '../test/support/shell_harness.dart';
import 'e2e/environment.dart';
import 'support/muted_player.dart';
import 'support/plugin_world.dart';

const _gutenberg = 'org.golpo.gutenberg';
const _site = 'https://www.gutenberg.org';

/// Dracula's number at Project Gutenberg, and its place in the frozen index.
const _ebook = '345';

const _bookId = 'dracula-audio';
const _bookTitle = 'Dracula';
const _chapters = 27;

/// Long enough to look at a chapter on a slow device, short enough to wait
/// for the next one.
const _chapterLength = Duration(seconds: 8);

String _audioFile(int chapter) => 'chapter-${'$chapter'.padLeft(2, '0')}.wav';

/// A silent WAV file (8 kHz, 16 bit, mono).
Uint8List _silence(Duration length) {
  const rate = 8000;
  final bytes = length.inSeconds * rate * 2;
  final wav = ByteData(44 + bytes);
  void text(int at, String s) {
    for (var i = 0; i < 4; i++) {
      wav.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  wav.setUint32(4, 36 + bytes, Endian.little);
  text(8, 'WAVE');
  text(12, 'fmt ');
  wav
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, rate, Endian.little)
    ..setUint32(28, rate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  text(36, 'data');
  wav.setUint32(40, bytes, Endian.little);
  return wav.buffer.asUint8List();
}

/// The server in place of the internet: the EPUB behind the redirect that
/// www.gutenberg.org answers with, and a LibriVox that knows no "dracula"
/// (its plugin is asked too).
void _serve(HttpsHarness https, List<int> epub) {
  const file = '/cache/epub/$_ebook/pg$_ebook-images-3.epub';
  https
    ..redirect('$_site/ebooks/$_ebook.epub3.images', '$_site$file')
    ..on('$_site$file', (request) {
      request.response
        ..headers.contentType = ContentType('application', 'epub+zip')
        ..contentLength = epub.length
        ..add(epub);
      return request.response.close();
    });
  serveJson(
    https,
    'https://librivox.org/api/feed/audiobooks',
    (_) => {'books': <Object>[]},
  );
  serveJson(
    https,
    'https://archive.org/advancedsearch.php',
    (_) => {
      'response': {'numFound': 0, 'start': 0, 'docs': <Object>[]},
    },
  );
}

void _saw(String what) => debugPrint('JOURNEY $what');

void main() {
  testWidgets('find a text, link it, follow the audio, listen from a chapter', (
    tester,
  ) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    // The mock client of the host's test binding would answer instead.
    HttpOverrides.global = null;
    // The production transfer policy verifies with the default certificate
    // authorities; this process (never the app) also trusts the throwaway one.
    trustTestCaInThisProcess();
    final root = Directory.systemTemp.createTempSync('golpo-text-');
    addTearDown(() => root.deleteSync(recursive: true));
    final https = (await tester.runAsync(HttpsHarness.start))!;
    addTearDown(https.close);
    _serve(
      https,
      File(
        '../packages/golpo_core/test/fixtures/companion/dracula-shortened.epub',
      ).readAsBytesSync(),
    );
    final bookFolder = Directory(
      '${root.path}/${ImportLayout.bookDirectory(_bookId).value}',
    )..createSync(recursive: true);
    final silence = _silence(_chapterLength);
    for (var i = 1; i <= _chapters; i++) {
      File('${bookFolder.path}/${_audioFile(i)}').writeAsBytesSync(silence);
    }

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
            defaultDuration: _chapterLength,
          );
    late final LibraryDatabase database;

    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          themeModeStoreProvider.overrideWithValue(themeStore()),
          appInfoProvider.overrideWithValue(testAppInfo),
          // Golpo's question about listening belongs to the journey "listening".
          listeningSwitchShownProvider.overrideWithValue(false),
          quietConnectivityOverride(),
          quietExternalLinkLauncherOverride(),
          updateReleasesRepoProvider.overrideWithValue(null),
          storageRootProvider.overrideWith(
            (ref) async => AppStorageRoot(root.path),
          ),
          // Opened as the app opens it, but closed by the test after the scope
          // is gone: nothing may still be writing then.
          libraryDatabaseProvider.overrideWith((ref) async {
            await ref.watch(firstFrameProvider.future);
            return database = await ref.read(libraryDatabaseOpenerProvider)(
              AppStorageRoot(root.path),
            );
          }),
          pluginHostBuilderProvider.overrideWith(
            (ref) =>
                (database, directory) => journeyPluginHost(
                  database: database,
                  root: directory,
                  https: https,
                  library: DriftLibraryRepository(
                    database,
                    features: ref.read(libraryFeatureRegistryProvider),
                  ),
                  storageRoot: AppStorageRoot(root.path),
                ),
          ),
          // The journey chooses the Dart engine on purpose (the native engine
          // is on by default on Android, task 3.45, and takes only port 443
          // behind the system's own name lookup).
          nativeTransferEngineBuilderProvider.overrideWithValue(null),
          downloadsOptionsProvider.overrideWithValue(
            DownloadsOptions(
              transferPolicy: SecureTransferPolicy(
                resolver: https.resolver,
                connector: https.connector,
              ),
            ),
          ),
          audioBackendProvider.overrideWith((ref) {
            ref.onDispose(() => unawaited(backend.dispose()));
            return backend;
          }),
          audioSessionPortProvider.overrideWithValue(null),
          mediaSessionConnectorProvider.overrideWithValue((_) async => null),
          notificationPermissionAskProvider.overrideWithValue(() async {}),
        ],
        child: const PluginHostStarter(
          child: DownloadsStarter(child: GolpoApp()),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    await until(
      tester,
      'the plugins start',
      () => container.read(pluginHostProvider).hasValue,
    );

    // ---- the library: the audiobook and another book
    final repository = (await tester.runAsync(
      () => container.read(libraryRepositoryProvider.future),
    ))!;
    await tester.runAsync(() async {
      await repository.createBook(
        const NewBook(title: 'A Christmas Carol', author: 'Charles Dickens'),
      );
      await repository.createBook(
        NewBook(
          id: _bookId,
          title: _bookTitle,
          author: 'Bram Stoker',
          files: [
            for (var i = 1; i <= _chapters; i++)
              NewBookFile(
                relativePath: _audioFile(i),
                durationMs: _chapterLength.inMilliseconds,
              ),
          ],
          chapters: [
            for (var i = 0; i < _chapters; i++)
              NewBookChapter(
                title: 'Chapter ${i + 1}',
                startMs: _chapterLength.inMilliseconds * i,
                endMs: _chapterLength.inMilliseconds * (i + 1),
              ),
          ],
        ),
      );
    });

    // ---- search for a text
    await tapTab(tester, 'Search');
    await until(
      tester,
      'the Search tab',
      () => find.byKey(searchFieldKey).evaluate().isNotEmpty,
    );
    await tester.enterText(find.byKey(searchFieldKey), 'dracula');
    // The device's keyboard covers the lower half of the list, and a row under
    // it is never built: close it first, as a reader does.
    FocusManager.instance.primaryFocus?.unfocus();
    final result = find.byKey(searchResultKey(_gutenberg, _ebook));
    await until(tester, 'the text result', () => result.evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await tester.ensureVisible(result);
    await tester.pumpAndSettle();
    expect(https.requestsTo('www.gutenberg.org'), isEmpty);
    expect(
      find.descendant(of: result, matching: find.text('Free text')),
      findsOneWidget,
    );
    await picture('search');
    _saw('search: "dracula" finds ebook $_ebook, Free text, without a request');

    // ---- choose the audiobook
    await tester.tap(result);
    final choice = find.byKey(chooseAudiobookRowKey(_bookId));
    await until(tester, 'the sheet', () => choice.evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    final rows = tester.widgetList<ChooseBookRow>(find.byType(ChooseBookRow));
    expect(rows.map((r) => r.row.book.title), [
      _bookTitle,
      'A Christmas Carol',
    ]);
    await picture('choose');
    _saw('choose: "$_bookTitle" is the first of ${rows.length} audiobooks');

    // ---- download and link
    await tester.tap(choice);
    final texts = (await tester.runAsync(
      () => container.read(companionTextCompositionProvider.future),
    ))!;
    CompanionTextLink? link;
    await until(tester, 'the text is linked', () async {
      link = await tester.runAsync<CompanionTextLink?>(
        () => texts.service.linkOf(_bookId),
      );
      return link != null;
    });
    expect(link!.format, TextFormat.epub);
    expect(link!.pluginId, _gutenberg);
    expect(link!.pluginItemId, _ebook);
    final requests = https.requestsTo('www.gutenberg.org');
    expect(requests.map((r) => r.path), [
      '/ebooks/$_ebook.epub3.images',
      '/cache/epub/$_ebook/pg$_ebook-images-3.epub',
    ], reason: 'the file was fetched once, from the server in this process');
    expect(requests.last.header('user-agent'), contains(_gutenberg));
    _saw('linked: ${link!.format.name}, ebook ${link!.pluginItemId}, one file');

    // ---- the card: 27 of 27
    await tapTab(tester, 'Library');
    final row = find.ancestor(
      of: find.text(_bookTitle),
      matching: find.byType(BookRow),
    );
    await until(tester, 'the library row', () => row.evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Actions for $_bookTitle'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(rowDetailsKey));
    final card = find.byKey(companionCardKey);
    await until(tester, 'the card', () => card.evaluate().isNotEmpty);
    await tester.ensureVisible(card);
    final summary = find.descendant(
      of: card,
      matching: find.textContaining('audio chapters matched'),
    );
    await until(tester, 'the summary', () => summary.evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await picture('card');
    final matched = tester.widget<Text>(summary).data!;
    _saw('matched: $matched');
    expect(matched, '$_chapters of $_chapters audio chapters matched');
    expect(
      find.descendant(
        of: card,
        matching: find.textContaining('Project Gutenberg'),
      ),
      findsWidgets,
    );

    // ---- read: the Text tab shows chapter 1 and nothing plays
    PlaybackState audio() =>
        container.read(playbackEngineProvider).requireValue.state;
    final heading = find.byKey(readerChapterTitleKey);
    String title() => heading.evaluate().isEmpty
        ? '(no reader)'
        : tester.widget<Text>(heading).data!;
    // The paragraph labelled "Audio is about here".
    String beside() {
      final marked = find.ancestor(
        of: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == readerMarkerLabel,
        ),
        matching: find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('reader-block-'),
        ),
      );
      final lines = find.descendant(
        of: marked,
        matching: find.byType(RichText),
      );
      return lines.evaluate().isEmpty
          ? '(no estimated paragraph)'
          : tester.widget<RichText>(lines.first).text.toPlainText();
    }

    String here() =>
        'audio chapter ${(audio().chapterIndex ?? -1) + 1} '
        '(${audio().isPlaying ? 'playing' : 'paused'}), text "${title()}", the estimate is in '
        '"${beside().split('.').first.replaceAll('\n', ' ')}"';
    // Waits for [done]; a journey that gives up says where it stood.
    Future<void> see(String what, bool Function() done) async {
      try {
        await until(tester, what, done, limit: const Duration(seconds: 30));
      } on TestFailure {
        _saw('gave up waiting: $what; ${here()}');
        await picture('stuck');
        rethrow;
      }
    }

    bool marked(String chapter) {
      final text = beside();
      return text.startsWith('Chapter $chapter, ') ||
          text.startsWith('CHAPTER $chapter\n');
    }

    final read = find.byKey(companionReadKey);
    await tester.ensureVisible(read);
    await tester.pumpAndSettle();
    await tester.tap(read);
    await see(
      'the Text tab shows chapter 1',
      () => title().startsWith('CHAPTER I ') && marked('I'),
    );
    expect(audio().isPlaying, isFalse, reason: 'Read does not start playback');
    expect(audio().chapterIndex, 0);
    expect(
      find.descendant(
        of: find.byType(ReaderView),
        matching: find.textContaining(
          'Chapter I, paragraph 1.',
          findRichText: true,
        ),
      ),
      findsWidgets,
    );
    await tester.pumpAndSettle();
    await picture('chapter-1');
    _saw('reading: ${here()}');

    // ---- the text follows the audio into the next chapter
    await tester.tap(find.byKey(playerPlayPauseKey));
    await see('the audio enters chapter 2', () => audio().chapterIndex == 1);
    await see(
      'the text follows into chapter 2',
      () => title().startsWith('CHAPTER II ') && marked('II'),
    );
    expect(audio().chapterIndex, 1, reason: 'followed while chapter 2 plays');
    expect(audio().isPlaying, isTrue);
    await picture('followed');
    _saw('followed: ${here()}');

    // ---- the listener goes to chapter 10 by hand
    FollowIndicator indicator() => tester
        .widget<FollowIndicatorButton>(find.byKey(followIndicatorKey))
        .indicator;
    expect(indicator().on, isTrue);
    await tester.tap(find.byKey(readerContentsButtonKey));
    final contents = find.byKey(readerContentsListKey);
    await see('the contents', () => contents.evaluate().isNotEmpty);
    final entry = find.descendant(
      of: contents,
      matching: find.textContaining('CHAPTER X '),
    );
    await tester.scrollUntilVisible(
      entry,
      100,
      scrollable: find.descendant(
        of: contents,
        matching: find.byType(Scrollable),
      ),
    );
    // On a phone the row can be built while it is still below the screen.
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    await tester.tap(entry);
    await see(
      'the text shows chapter 10',
      () => title().startsWith('CHAPTER X '),
    );
    final listen = find.byKey(listenFromChapterKey);
    await see('Listen from this chapter', () => listen.evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(
      indicator().on,
      isFalse,
      reason: 'choosing a chapter ends following',
    );
    expect(audio().chapterIndex, lessThan(9));
    await picture('chapter-10');
    _saw('browsing: ${here()}');

    // ---- "Listen from this chapter" moves the audio there and follows again
    await tester.tap(listen);
    // The text must stay where the listener is reading, also while the audio is
    // still on its way.
    final shown = <String>{};
    await see('the audio is in chapter 10', () {
      shown.add(title());
      return audio().chapterIndex == 9;
    });
    expect(
      audio().positionInChapter,
      lessThan(_chapterLength ~/ 2),
      reason: 'from the start of the chapter',
    );
    expect(audio().isPlaying, isTrue, reason: 'it was playing');
    await see('following again', () {
      shown.add(title());
      return indicator().on && marked('X');
    });
    expect(shown, {title()}, reason: 'the text did not leave the chapter');
    expect(title(), startsWith('CHAPTER X '));
    expect(listen, findsNothing);
    await picture('listening');
    _saw('listening: ${here()}');
    await see(
      'the text follows into chapter 11',
      () =>
          audio().chapterIndex == 10 &&
          title().startsWith('CHAPTER XI ') &&
          marked('XI'),
    );
    expect(audio().error, isNull);
    _saw('followed again: ${here()}');

    // ---- close: the player saves, the pipeline and the host shut down
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(database.close);
  });
}
