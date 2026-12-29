// Device journey: what goes wrong with a companion text while the listener
// goes on listening (add-companion-texts task 5.3;
// features/companion-texts/faults_journey.feature).
//
// "Dracula" plays all the time, and one thing breaks:
//  - the process is killed while the text downloads, and killed again while
//    the finished file is being prepared;
//  - the converted text is deleted, once behind an open Text tab and once
//    before the tab opens;
//  - the plugin is removed while its text downloads in place of a good one;
//  - in place of the text that should replace a good one comes a damaged file,
//    one that is cut short, and a web page.
// Every time three things must hold: the listener is told what is the matter,
// the library and the link are what they were (or what they should become)
// with no half file anywhere, and the sound went on. The sound is measured
// (support/sound_watch.dart), and the last test interrupts it on purpose to
// show that the measuring sees it.
//
// Real and not real: as in companion_text_journey_test.dart, except that the
// audiobook is one silent file with 27 chapters, so that the player's position
// runs through. The faults are put in at the edges: the HTTPS server inside
// this process, the files on the disk, and a gate in front of or behind the
// app's own worker that checks and converts a text.
//
// THE KILL. A process cannot kill itself and go on testing. What stands in for
// it is a new app over a copy of the database and the files as they were at
// that moment (DownloadJourney.kill): nothing that the old app did on its way
// out reaches the new one. The sound cannot outlive a process, so for the kill
// "uninterrupted" is measured up to it and again after the listener has pressed
// play in the new app. Not shown: what the system does to a killed app, a write
// that the kill cuts in two, and Android's background download engine.
//
// Each fault prints lines "JOURNEY <fault>: <what was seen>"; the feature
// file's steps read them.
//
// On the host it runs through `app/test/e2e/`.
@Timeout(Duration(seconds: 240))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/choose/choose_audiobook_sheet.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart';
import 'package:golpo/features/companion_text/companion_text_confirmations.dart';
import 'package:golpo/features/downloads/downloads_composition.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/player/text/chrome/reader_top_row.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';
import 'package:golpo/features/player/text/reader/reader_states.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/detail/plugin_remove_dialog.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/list/plugin_row.dart';
import 'package:golpo/features/search/search_results.dart';
import 'package:golpo/features/search/search_screen.dart';
import 'package:golpo/features/settings/settings_screen.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:material_ui/material_ui.dart' show FilledButton;

import '../test/support/range_file_server.dart';
import 'e2e/environment.dart';
import 'support/download_journey.dart';
import 'support/plugin_world.dart';
import 'support/sound_watch.dart';

const _gutenberg = 'org.golpo.gutenberg';
const _site = 'https://www.gutenberg.org';

/// Dracula's number at Project Gutenberg, and where its file is.
const _ebook = '345';
const _served = 'cache/epub/$_ebook/pg$_ebook-images-3.epub';

const _bookId = 'dracula-audio';
const _bookTitle = 'Dracula';
const _bookFile = 'dracula.wav';

const _numerals = [
  'I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX', //
  'X', 'XI', 'XII', 'XIII', 'XIV', 'XV', 'XVI', 'XVII', 'XVIII',
  'XIX', 'XX', 'XXI', 'XXII', 'XXIII', 'XXIV', 'XXV', 'XXVI', 'XXVII',
];
const _chapterLength = Duration(seconds: 12);
final _bookLength = _chapterLength * _numerals.length;

void _saw(String what) => debugPrint('JOURNEY $what');

/// A silent WAV file (8 kHz, 8 bit, mono).
Uint8List _silence(Duration length) {
  const rate = 8000;
  final bytes = length.inSeconds * rate;
  final wav = Uint8List(44 + bytes)..fillRange(44, 44 + bytes, 0x80);
  final head = ByteData.sublistView(wav);
  void text(int at, String s) => wav.setAll(at, s.codeUnits);
  text(0, 'RIFF');
  head.setUint32(4, 36 + bytes, Endian.little);
  text(8, 'WAVEfmt ');
  head
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, rate, Endian.little)
    ..setUint32(28, rate, Endian.little)
    ..setUint16(32, 1, Endian.little)
    ..setUint16(34, 8, Endian.little);
  text(36, 'data');
  head.setUint32(40, bytes, Endian.little);
  return wav;
}

/// The app's own text worker with a gate: [before] its work (nothing is
/// written yet) or after it (the whole text lies in staging).
final class _GatedWorker implements TextIngestWorker {
  _GatedWorker({required this.before});

  final bool before;
  final _gate = Completer<void>();
  final _worker = const IsolateTextIngestWorker.production();

  /// Whether a text waits at the gate.
  var waiting = false;

  void open() => _gate.complete();

  Future<void> _wait() {
    waiting = true;
    return _gate.future;
  }

  @override
  Future<TextPrepareResult> prepare(
    TextPrepareJob job, {
    required ImportCancelToken cancelToken,
    void Function(TextIngestProgress progress)? onProgress,
  }) async {
    if (before) await _wait();
    final result = await _worker.prepare(
      job,
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
    if (!before) await _wait();
    return result;
  }
}

/// The listener, the audiobook and the place the texts come from.
final class _Listener {
  _Listener._(this.tester, this.app, this.epub);

  /// Starts the app with "Dracula" in its library; with [goodText] a text from
  /// a file is linked to it, with a correction of the listener's own.
  static Future<_Listener> start(
    WidgetTester tester, {
    bool goodText = false,
  }) async {
    final app = await DownloadJourney.start(
      tester,
      fileLength: _bookLength,
      soundInRealTime: true,
    );
    final it = _Listener._(tester, app, File(_epubFixture).readAsBytesSync());
    addTearDown(it.texts.releaseAll);
    it._serve();
    final folder = Directory(
      '${app.root.path}/${ImportLayout.bookDirectory(_bookId).value}',
    )..createSync(recursive: true);
    File('${folder.path}/$_bookFile').writeAsBytesSync(_silence(_bookLength));
    await app.launch();
    await tester.runAsync(() async {
      final library = await app.container.read(
        libraryRepositoryProvider.future,
      );
      await library.createBook(
        const NewBook(title: 'A Christmas Carol', author: 'Charles Dickens'),
      );
      await library.createBook(
        NewBook(
          id: _bookId,
          title: _bookTitle,
          author: 'Bram Stoker',
          files: [
            NewBookFile(
              relativePath: _bookFile,
              durationMs: _bookLength.inMilliseconds,
            ),
          ],
          chapters: [
            for (var i = 0; i < _numerals.length; i++)
              NewBookChapter(
                title: 'Chapter ${i + 1}',
                startMs: _chapterLength.inMilliseconds * i,
                endMs: _chapterLength.inMilliseconds * (i + 1),
              ),
          ],
        ),
      );
    });
    if (goodText) await tester.runAsync(it._linkGoodText);
    return it;
  }

  static const _epubFixture =
      '../packages/golpo_core/test/fixtures/companion/dracula-shortened.epub';

  final WidgetTester tester;
  final DownloadJourney app;

  /// The good file.
  final Uint8List epub;

  /// What the site serves, and every request for it.
  final texts = RangeFiles();

  ServedFile serve(Uint8List bytes) => texts.files[_served] = ServedFile(bytes);

  void _serve() {
    serve(epub);
    app.https
      ..redirect('$_site/ebooks/$_ebook.epub3.images', '$_site/$_served')
      ..on('$_site/$_served', (request) {
        request.response.headers.contentType = ContentType(
          'application',
          'epub+zip',
        );
        return texts.handle(request);
      });
    // The other plugins are asked too and know no "dracula".
    serveJson(
      app.https,
      'https://librivox.org/api/feed/audiobooks',
      (_) => {'books': <Object>[]},
    );
    serveJson(
      app.https,
      'https://archive.org/advancedsearch.php',
      (_) => {
        'response': {'numFound': 0, 'start': 0, 'docs': <Object>[]},
      },
    );
  }

  Future<CompanionTextComposition> get _texts =>
      app.container.read(companionTextCompositionProvider.future);

  Future<void> _linkGoodText() async {
    final companion = await _texts;
    await companion.launch();
    final outcome = await companion.service
        .link(
          TextFileSource(
            path: File(_epubFixture).absolute.path,
            sizeBytes: epub.length,
            displayName: 'dracula.epub',
          ),
          bookId: _bookId,
        )
        .outcome;
    final linked = outcome as CompanionLinked;
    final opened =
        await companion.opener.open(linked.link.id) as CompanionTextOpened;
    final words = (await opened.text.wordIndex())!;
    final corrected =
        await CorrectionPointStore(
          await app.container.read(libraryDatabaseProvider.future),
        ).add(
          bookId: _bookId,
          audioChapter: 20,
          audioMs: 5000,
          word: 3,
          chapter: words.chapters.firstWhere((c) => c.totalWords > 10),
          durationMs: _chapterLength.inMilliseconds,
        );
    expect(corrected.status, CorrectionStatus.stored);
  }

  // ---- what is on the screen and what is behind it

  /// Waits for [finder]; says what is on the screen when it does not come.
  Future<void> shown(String what, Finder finder) async {
    try {
      await until(tester, what, () => finder.evaluate().isNotEmpty);
    } on TestFailure {
      final there = [
        for (final e in find.byType(Text).evaluate()) ?(e.widget as Text).data,
      ];
      debugPrint('gave up waiting; on the screen: ${there.join(' | ')}');
      rethrow;
    }
  }

  PlaybackState get playing => app.playback;

  Future<CompanionTextLink?> link() async =>
      tester.runAsync<CompanionTextLink?>(
        () async => (await _texts).service.linkOf(_bookId),
      );

  /// Everything stored about texts: the rows, and the files by their content.
  Future<Map<String, Object>> stored() async => (await tester.runAsync(
    () async {
      final database = await app.container.read(libraryDatabaseProvider.future);
      final all = <String, Object>{};
      for (final table in [
        'companion_texts',
        'text_chapter_matches',
        'text_correction_points',
      ]) {
        final rows = await database.customSelect('SELECT * FROM $table').get();
        all[table] = [for (final r in rows) '${r.data}']..sort();
      }
      for (final file in _filesIn('Texts')) {
        final bytes = File('${app.root.path}/$file').readAsBytesSync();
        all[file] = '${bytes.length} bytes, ${Object.hashAll(bytes)}';
      }
      return all;
    },
  ))!;

  List<String> _filesIn(String folder) {
    final dir = Directory('${app.root.path}/$folder');
    if (!dir.existsSync()) return const [];
    return [
      for (final f in dir.listSync(recursive: true))
        if (f is File) f.path.substring(app.root.path.length + 1),
    ]..sort();
  }

  /// Files of a text that is not finished, wherever one could lie.
  List<String> get unfinished => [
    ..._filesIn(TextIngestLayout.stagingDirectory),
    ..._filesIn(downloadsDirectoryName),
    for (final f in _filesIn('Texts'))
      if (f.endsWith(TextIngestLayout.inProgressMarker)) f,
  ];

  List<Directory> get textFolders {
    final dir = Directory('${app.root.path}/Texts');
    return dir.existsSync()
        ? dir.listSync().whereType<Directory>().toList()
        : const [];
  }

  /// The library: both audiobooks, and the sound file as it was.
  Future<void> booksAreThere() async {
    expect((await app.books()).map((b) => b.title), {
      _bookTitle,
      'A Christmas Carol',
    }, reason: 'both audiobooks, once each');
    final sound = File(
      '${app.root.path}/${ImportLayout.bookDirectory(_bookId).value}/'
      '$_bookFile',
    );
    expect(sound.lengthSync(), 44 + _bookLength.inSeconds * 8000);
  }

  // ---- what the listener does

  /// Taps "Dracula" in the library, waits until it sounds and goes back to
  /// the library: the mini player plays on.
  Future<void> play() async {
    await tapTab(tester, 'Library');
    await tapWhenStill(
      tester,
      'the library row',
      find.descendant(
        of: find.byType(BookRow),
        matching: find.text(_bookTitle),
      ),
    );
    await sounds();
    await closePlayer();
  }

  Future<void> closePlayer() async {
    await tapWhenStill(tester, 'close', find.byKey(playerCloseKey));
    await until(
      tester,
      'the player is closed',
      () =>
          find.byKey(playerPlayPauseKey).evaluate().isEmpty &&
          find.byKey(miniPlayerKey).evaluate().isNotEmpty,
    );
  }

  Future<void> sounds() async {
    await until(
      tester,
      'the book plays',
      () => app.playback.status == PlaybackStatus.playing,
    );
    final from = app.audio.position;
    await until(
      tester,
      'the sound moves',
      () => app.audio.position > from + const Duration(milliseconds: 500),
    );
  }

  /// Finds the text in Search and chooses "Dracula" for it; [replace]: the
  /// audiobook has a text, and the listener confirms.
  Future<void> chooseText({bool replace = false}) async {
    await tapTab(tester, 'Search');
    await shown('the Search tab', find.byKey(searchFieldKey));
    final result = find.byKey(searchResultKey(_gutenberg, _ebook));
    if (result.evaluate().isEmpty) {
      await tester.enterText(find.byKey(searchFieldKey), 'dracula');
      // A real keyboard covers half the screen, and the list builds only the
      // results that it shows: away with it before waiting for one.
      FocusManager.instance.primaryFocus?.unfocus();
      await shown('the text result', result);
    }
    await tapWhenStill(tester, 'the text result', result);
    await tapWhenStill(
      tester,
      'the audiobook',
      find.byKey(chooseAudiobookRowKey(_bookId)),
    );
    if (replace) {
      await tapWhenStill(
        tester,
        'Replace',
        find.byKey(companionReplaceConfirmKey),
      );
    }
    await until(
      tester,
      'the text is in the download queue',
      () async => (await app.downloads()).isNotEmpty,
    );
  }

  /// Waits until [bytes] of the text are on the disk, the rest held back.
  Future<void> arrived(int bytes) =>
      until(tester, '$bytes bytes of the text are on the disk', () async {
        final entry = (await app.downloads()).single;
        final part = File(
          DownloadPaths('${app.root.path}/$downloadsDirectoryName')
              .partFile(entry.id, 0),
        );
        return part.existsSync() && part.lengthSync() == bytes;
      });

  /// Opens the card of "Dracula" on its details page.
  Future<Finder> openCard() async {
    final card = find.byKey(companionCardKey);
    // A tap on the tab that is open goes back to its first page.
    if (card.evaluate().isEmpty) await tapTab(tester, 'Library');
    final actions = find.byTooltip('Actions for $_bookTitle');
    await until(
      tester,
      'the library',
      () => card.evaluate().isNotEmpty || actions.evaluate().isNotEmpty,
    );
    if (card.evaluate().isEmpty) {
      await tapWhenStill(tester, 'the actions', actions);
      await tapWhenStill(tester, 'Details', find.byKey(rowDetailsKey));
      await shown('the card', card);
    }
    await tester.ensureVisible(card);
    return card;
  }

  /// Waits until the card says [words].
  Future<void> cardSays(String words) async => shown(
    'the card says "$words"',
    find.descendant(of: await openCard(), matching: find.textContaining(words)),
  );

  static const allMatched = '27 of 27 audio chapters matched';

  // The Text tab.

  Future<void> openText() async {
    if (find.byKey(playerPlayPauseKey).evaluate().isEmpty) {
      await tapWhenStill(
        tester,
        'the mini player',
        find.byKey(miniPlayerOpenKey),
      );
    }
    await tapWhenStill(tester, 'Text', find.byKey(playerTabTextKey));
  }

  /// The chapter the Text tab shows, "II" for "CHAPTER II ...".
  String? get textChapter {
    final heading = find.byKey(readerChapterTitleKey);
    if (heading.evaluate().isEmpty) return null;
    return RegExp(r'^CHAPTER ([IVX]+)\b')
        .firstMatch(tester.widget<Text>(heading).data!)
        ?.group(1);
  }

  String get audioChapter => _numerals[playing.chapterIndex!];

  /// Waits until the text shows the chapter that plays; answers its numeral.
  Future<String> textIsBesideAudio() async {
    await until(
      tester,
      'the text shows the chapter that plays',
      () => textChapter == audioChapter,
    );
    return audioChapter;
  }
}

/// "at least 3 s", so that a line says that something was measured.
String _heard(Duration sound) {
  expect(sound, greaterThan(const Duration(seconds: 1)));
  return 'the sound went on';
}

void main() {
  testWidgets('the process is killed', (tester) async {
    final it = await _Listener.start(tester);
    final app = it.app;
    final half = it.epub.length ~/ 2;
    it.texts.files[_served]!.holdAfter = half;
    await it.play();
    var sound = await SoundWatch.start(app);
    await it.chooseText();
    await it.arrived(half);
    await it.cardSays('Downloading the text');
    expect(await it.link(), isNull);
    expect(it.textFolders, isEmpty);
    await picture('downloading');
    final entry = (await app.downloads()).single.id;
    _heard(await sound.wentOn('the text downloads'));
    final heard = it.playing.position;
    _saw('killed: half of the text is there, nothing linked');
    await app.kill();

    // ---- a new process: the download goes on; killed while it is prepared
    final worker = _GatedWorker(before: false);
    app.textWorker = worker;
    await app.launch();
    await it.booksAreThere();
    expect((await app.downloads()).single.id, entry, reason: 'the same entry');
    await it.play();
    expect(
      (it.playing.position - heard).inSeconds.abs(),
      lessThan(12),
      reason: 'the listener keeps the place',
    );
    sound = await SoundWatch.start(app);
    await until(tester, 'the text is prepared', () => worker.waiting);
    expect(
      it._filesIn(TextIngestLayout.stagingDirectory),
      isNotEmpty,
      reason: 'or the kill would leave nothing to clear away',
    );
    expect(await it.link(), isNull);
    expect(it.textFolders, isEmpty);
    await it.cardSays('Adding');
    _heard(await sound.wentOn('the text is prepared'));
    _saw('killed again: the text is prepared, nothing linked');
    await app.kill();
    expect(it.unfinished, isNotEmpty);

    // ---- a new process again: now the text arrives
    final gate = app.textWorker = _GatedWorker(before: true);
    await app.launch();
    await it.play();
    sound = await SoundWatch.start(app);
    gate.open();
    await until(
      tester,
      'the text is linked',
      () async => await it.link() != null,
    );
    await it.cardSays(_Listener.allMatched);
    await until(
      tester,
      'the download is finished',
      () async =>
          (await app.downloads()).single.state == DownloadEntryState.finished,
    );
    final link = (await it.link())!;
    expect(link.pluginItemId, _ebook);
    expect(link.size, it.epub.length);
    expect(it.textFolders, hasLength(1), reason: 'one text, no second copy');
    expect(it.unfinished, isEmpty);
    expect(it.texts.requests, [
      (path: _served, range: null, status: HttpStatus.ok),
      (path: _served, range: 'bytes=$half-', status: HttpStatus.partialContent),
    ], reason: 'every byte was fetched once');
    await it.booksAreThere();
    await it.openText();
    await it.textIsBesideAudio();
    await picture('after-kill');
    _saw(
      'killed end: one text, every byte fetched once, '
      '${_heard(await sound.wentOn('the text is linked'))}',
    );
    await app.close();
  });

  testWidgets('the converted text is deleted', (tester) async {
    final it = await _Listener.start(tester, goodText: true);
    final app = it.app;
    final before = await it.stored();
    final link = (await it.link())!;
    final cache = Directory('${app.root.path}/Texts/${link.id}/chapters');
    expect(cache.existsSync(), isTrue);
    await it.play();
    await it.openText();
    await it.textIsBesideAudio();
    final sound = await SoundWatch.start(app);

    // ---- behind an open Text tab: the next chapters are not in memory
    cache.deleteSync(recursive: true);
    final from = it.playing.chapterIndex!;
    await until(
      tester,
      'the audio is two chapters on, the text beside it',
      () =>
          it.playing.chapterIndex! >= from + 2 &&
          it.textChapter == it.audioChapter,
    );
    expect(await it.stored(), before, reason: 'the same text was made again');
    _saw('cache deleted: the open text follows two chapters on');

    // ---- before the tab opens: the listener sees that the text is prepared
    _heard(await sound.wentOn('the open text is made again'));
    await app.close();
    final gate = app.textWorker = _GatedWorker(before: false);
    cache.deleteSync(recursive: true);
    await app.launch();
    await it.play();
    final again = await SoundWatch.start(app);
    await it.openText();
    await until(tester, 'the text is made again', () => gate.waiting);
    await it.shown(
      '"${ReaderStateText.converting}"',
      find.textContaining(ReaderStateText.converting),
    );
    expect(find.text(ReaderStateText.convertingDetail), findsOneWidget);
    await picture('preparing');
    gate.open();
    await it.textIsBesideAudio();
    expect(await it.stored(), before, reason: 'the same text was made again');
    expect(it.unfinished, isEmpty);
    expect(it.texts.requests, isEmpty, reason: 'made from the stored file');
    await it.booksAreThere();
    _saw(
      'cache deleted end: the same text and link, no request, '
      '${_heard(await again.wentOn('the text is made again'))}',
    );
    await app.close();
  });

  testWidgets('the plugin is removed', (tester) async {
    final it = await _Listener.start(tester, goodText: true);
    final app = it.app;
    final before = await it.stored();
    final half = it.epub.length ~/ 2;
    it.texts.files[_served]!.holdAfter = half;
    await it.play();
    final sound = await SoundWatch.start(app);
    await it.chooseText(replace: true);
    await it.arrived(half);
    await it.cardSays('Downloading the text');
    expect(await it.stored(), before, reason: 'the good text is untouched');

    // ---- Settings, Plugins, Project Gutenberg, Remove
    Future<void> scrollTo(Key key, Finder screen) async {
      await it.shown('the page with $key', screen);
      await tester.scrollUntilVisible(
        find.byKey(key),
        200,
        scrollable: find
            .descendant(of: screen, matching: find.byType(Scrollable))
            .first,
      );
      await tapWhenStill(tester, '$key', find.byKey(key));
    }

    await tapTab(tester, 'Settings');
    await scrollTo(pluginsRowKey, find.byType(SettingsScreen));
    await scrollTo(pluginInfoKey(_gutenberg), find.byKey(pluginListKey));
    await scrollTo(detailRemoveKey, find.byKey(detailListKey));
    await it.shown('the question', find.byKey(removeDialogKey));
    expect(
      tester.widget<Text>(find.byKey(removeDownloadsKey)).data,
      '1 download from this plugin is in progress and will be cancelled.',
    );
    await picture('remove');
    final confirm = find.byKey(removeConfirmKey);
    await until(
      tester,
      'Remove can be tapped',
      () => tester.widget<FilledButton>(confirm).onPressed != null,
    );
    await tapWhenStill(tester, 'Remove', confirm);
    await until(
      tester,
      'the plugin is gone from the list',
      () =>
          find.byKey(pluginListKey).evaluate().isNotEmpty &&
          find.byKey(pluginRowKey(_gutenberg)).evaluate().isEmpty,
    );
    // Whatever the site still sends, nobody takes it.
    it.texts.releaseAll();
    expect(await app.downloads(), isEmpty, reason: 'the download is cancelled');
    await it.cardSays(_Listener.allMatched);
    expect(find.byKey(companionCancelKey), findsNothing);
    expect(it.unfinished, isEmpty);
    expect(await it.stored(), before, reason: 'the good text is untouched');
    expect(it.texts.requests, hasLength(1));
    await it.booksAreThere();
    _saw('plugin removed: the download is cancelled, no half file');
    await it.openText();
    await it.textIsBesideAudio();
    await picture('after-removal');
    _saw(
      'plugin removed end: the text from before is linked and opens, '
      '${_heard(await sound.wentOn('the plugin is removed'))}',
    );
    await app.close();
  });

  testWidgets('a damaged file should replace a good one', (tester) async {
    final it = await _Listener.start(tester, goodText: true);
    final app = it.app;
    final before = await it.stored();
    final middle = it.epub.length ~/ 2;
    final damaged = Uint8List.fromList(it.epub);
    for (var i = middle; i < middle + 64; i++) {
      damaged[i] ^= 0xff;
    }
    await it.play();
    final sound = await SoundWatch.start(app);
    const unreadable = 'This text file is damaged or empty.';
    for (final (name, bytes, sentence) in [
      ('damaged file', damaged, unreadable),
      ('cut short file', Uint8List.sublistView(it.epub, 0, middle), unreadable),
      (
        'web page',
        utf8.encode(
          '<!DOCTYPE html>\n<html><body><p>Too many requests.</p></body></html>',
        ),
        'This text is not an EPUB, MOBI or plain text file.',
      ),
    ]) {
      it.serve(bytes);
      final asked = it.texts.requests.length;
      await it.chooseText(replace: true);
      await until(
        tester,
        'the $name is refused',
        () async =>
            (await app.downloads()).single.state ==
            DownloadEntryState.needsAttention,
      );
      expect(await it.stored(), before, reason: 'the good text is untouched');
      await it.cardSays(sentence);
      expect(
        find.byKey(companionRetryKey),
        findsNothing,
        reason: 'the same file would come again',
      );
      if (name == 'damaged file') {
        await picture('damaged');
        // The good text can be read meanwhile.
        await it.openText();
        await it.textIsBesideAudio();
        await it.closePlayer();
      }
      await tapWhenStill(tester, 'Cancel', find.byKey(companionCancelKey));
      await it.cardSays(_Listener.allMatched);
      expect(await app.downloads(), isEmpty);
      expect(it.unfinished, isEmpty);
      expect(await it.stored(), before, reason: 'the good text is untouched');
      expect(it.texts.requests, hasLength(asked + 1), reason: 'asked once');
      _saw(
        '$name: refused, the text from before is linked'
        '${name == 'damaged file' ? ' and opens meanwhile' : ''}',
      );
    }
    await it.booksAreThere();
    _saw(
      'corrupt file end: '
      '${_heard(await sound.wentOn('the files are refused'))}',
    );
    await app.close();
  });

  testWidgets('the measuring sees an interruption', (tester) async {
    final it = await _Listener.start(tester);
    final app = it.app;
    await it.play();
    final toggle = find.byKey(miniPlayerPlayPauseKey);
    var sound = await SoundWatch.start(app);
    await tapWhenStill(tester, 'Pause', toggle);
    await until(
      tester,
      'the pause',
      () => it.playing.status == PlaybackStatus.paused,
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    await tapWhenStill(tester, 'Play', toggle);
    await it.sounds();
    final paused = await sound.stop();
    expect(paused.drift, greaterThan(const Duration(milliseconds: 900)));
    expect(paused.silent, greaterThan(0));
    expect(paused.calls, containsAllInOrder(['pause', 'play']));
    expect(paused.states, contains('paused'));

    // A gap that the app knows nothing about, where the player tells.
    sound = await SoundWatch.start(app);
    final seesGaps = sound.probe.seesGaps;
    if (seesGaps) await sound.probe.stall(const Duration(seconds: 2));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 4)),
    );
    final stalled = await sound.stop();
    if (seesGaps) {
      expect(stalled.problems, isNotEmpty, reason: 'two seconds of silence');
      expect(stalled.calls, isEmpty);
    } else {
      expect(stalled.problems, isEmpty);
    }
    report(
      'JOURNEY measured sound: a pause is seen, a gap '
      '${seesGaps ? 'is seen' : 'would NOT be seen here'}',
    );
    await app.close();
  });
}
