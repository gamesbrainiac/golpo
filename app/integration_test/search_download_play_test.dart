// Device journey: find a book through a plugin, download it, play it
// (bootstrap-foundation task 7.21; add-search-and-downloads task 4.2,
// features/search-to-listen/device_journey.feature).
//
// Through the app's own screens, twice:
//  1. a free book of the app's own LibriVox plugin: type in Search, tap the
//     result, tap Download, wait until the library has the book, tap it and
//     listen to the end;
//  2. a book that costs a credit, of a store that needs an account: search,
//     read its details, sign in, look at the confirmation and say no, say yes,
//     play the first file from the Downloads tab while the second one is
//     still on its way, and go on listening when the finished book has moved
//     to the library.
//
// Real on the device: the whole app in real time on the real display, the
// plugins in the native sandbox, their search, details, account, acquire and
// download calls, the download manager with the Dart transfer engine and the
// production connection policy (HTTPS on 443, allowlist, address and
// certificate checks), the part files, the check and the hand-over to the
// library, the library database, and SOUND: the downloaded MP3s are decoded
// and played by the real just_audio player, at volume zero whatever the app
// asks.
//
// Not real:
//  - the internet: the catalogue, the store and the files (made-up silent
//    MP3s) are answered by an HTTPS server inside this process; the name
//    lookup and the socket are the test's (support/plugin_world.dart).
//    Nothing is ever asked of librivox.org or archive.org;
//  - the store's sign-in page: a stand-in signs in at once
//    (`sign-in-web-view` is the journey about that sheet);
//  - the BACKGROUND engine: it accepts only port 443 behind the system's own
//    name lookup, which no server on the device can offer, so the bytes go
//    through the Dart engine; `background_engine_test.dart` covers what can be;
//  - audio focus and the media notification are left out on purpose, so a run
//    never pauses what the listener plays in another app;
//  - connectivity is fixed to Wi-Fi; secrets are kept in memory.
//
// Each step of the second part prints one line, "JOURNEY <step>: <what was
// seen>"; the feature file's steps read them, and the first one missing is the
// step that failed.
//
// On the host it runs through `app/test/e2e/` with the fake audio backend.
@Timeout(Duration(seconds: 150))
library;

import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';
import 'package:golpo/features/downloads/downloads_row_keys.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/plugins/confirm/spend_confirmation_sheet.dart';
import 'package:golpo/features/search/search_results.dart';
import 'package:golpo/features/search/search_screen.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/testing.dart';
import 'package:material_ui/material_ui.dart' show FilledButton;

import 'e2e/environment.dart';
import 'support/credit_store_world.dart';
import 'support/download_journey.dart';
import 'support/plugin_world.dart';

const _librivox = 'org.golpo.librivox';
const _title = 'The Tablet Test';
const _item = 'tablet_test_librivox';
const _file = 'tablettest_01_nobody_64kb.mp3';

/// The catalogue's record of the one made-up book: one chapter.
const _record = {
  'id': '99901',
  'title': _title,
  'description': 'Made up for the device test.',
  'url_librivox': 'https://librivox.org/the-tablet-test/',
  'url_iarchive': 'https://archive.org/details/$_item',
  'language': 'English',
  'copyright_year': '2001',
  'num_sections': '1',
  'totaltimesecs': 3,
  'authors': [
    {'id': '1', 'first_name': 'Nobody', 'last_name': 'Real'},
  ],
  'sections': [
    {
      'id': '1',
      'section_number': '1',
      'title': 'The only chapter',
      'listen_url': 'https://archive.org/download/$_item/$_file',
      'playtime': '3',
      'readers': [
        {'reader_id': '1', 'display_name': 'Nobody'},
      ],
    },
  ],
};

void _serveBook(HttpsHarness https, List<int> audio) {
  serveJson(
    https,
    'https://librivox.org/api/feed/audiobooks',
    (_) => {
      'books': [_record],
    },
  );
  // The plugin also asks archive.org's search for words inside a title when the feed gave fewer than a page (task 7.7).
  serveJson(
    https,
    'https://archive.org/advancedsearch.php',
    (_) => {
      'response': {'numFound': 0, 'start': 0, 'docs': <Object>[]},
    },
  );
  serveJson(
    https,
    'https://archive.org/metadata/$_item',
    (_) => {
      'metadata': {'identifier': _item, 'title': _title},
      'files': [
        {'name': _file, 'size': '${audio.length}', 'format': '64Kbps MP3'},
      ],
    },
  );
  https.on('https://archive.org/download/$_item/$_file', (request) {
    request.response
      ..headers.contentType = ContentType('audio', 'mpeg')
      ..contentLength = audio.length
      ..add(audio);
    return request.response.close();
  });
}

void _saw(String what) => debugPrint('JOURNEY $what');

Future<void> _shown(WidgetTester tester, String what, Finder finder) =>
    until(tester, what, () => finder.evaluate().isNotEmpty);

/// Types [title] in the Search tab and answers the row of [item].
Future<Finder> _search(
  WidgetTester tester,
  String title,
  String plugin,
  String item,
) async {
  await tapTab(tester, 'Search');
  await _shown(tester, 'the Search tab', find.byKey(searchFieldKey));
  await tester.enterText(find.byKey(searchFieldKey), title);
  final result = find.byKey(searchResultKey(plugin, item));
  await _shown(tester, 'the search result "$title"', result);
  FocusManager.instance.primaryFocus?.unfocus();
  return result;
}

/// The row of [title] in the Library tab.
Finder _libraryRow(String title) =>
    find.descendant(of: find.byType(BookRow), matching: find.text(title));

void main() {
  testWidgets('search, download and play a book', (tester) async {
    final app = await DownloadJourney.start(
      tester,
      fileLength: const Duration(seconds: 3),
    );
    _serveBook(
      app.https,
      File('../packages/golpo_core/test/fixtures/audio/chapters.mp3')
          .readAsBytesSync(),
    );
    await app.launch();

    // ---- search
    final result = await _search(tester, _title, _librivox, '99901');
    await tester.pumpAndSettle();
    await picture('search');

    // ---- download
    await tapWhenStill(tester, 'the result', result);
    await tapWhenStill(
      tester,
      'Download on the book page',
      find.byKey(pluginBookPrimaryKey),
    );
    var books = const <LibraryBook>[];
    await until(tester, 'the library has the book', () async {
      books = await app.books();
      return books.isNotEmpty;
    });
    expect(books.single.title, _title);
    expect(
      app.https.requestsTo('archive.org').where((r) => r.path.endsWith('.mp3')),
      hasLength(1),
      reason: 'the file was fetched once, from the server in this process',
    );
    await picture('downloaded');

    // ---- play
    await tapTab(tester, 'Library');
    await tapWhenStill(tester, 'the library row', _libraryRow(_title));
    await _shown(tester, 'the player', find.byKey(playerPlayPauseKey));
    await app.listenUntil(
      'one second of the book is played',
      () => app.playback.position >= const Duration(seconds: 1),
    );
    await picture('playing');
    expect(app.playback.error, isNull);
    await app.listenUntil(
      'the book ends',
      () => app.playback.status == PlaybackStatus.completed,
    );
    await app.close();
  });

  testWidgets('use a credit, listen while it downloads, keep one book', (
    tester,
  ) async {
    // The first file outlasts every step that listens to it.
    const minute = Duration(minutes: 1);
    const lengths = [minute, minute, minute];
    final app = await DownloadJourney.start(tester, fileLength: minute);
    final (plugins, world) = (await tester.runAsync(
      () async => (
        await creditStorePlugins(),
        await CreditStoreWorld.mount(app.https, lengths: lengths),
      ),
    ))!;
    final store = world.store;
    // The second file stops half way until the journey lets it go on.
    final second = world.file(1);
    second.holdAfter = second.bytes.length ~/ 2;
    // Whatever fails below, no response stays open.
    addTearDown(world.files.releaseAll);
    final signIn = SignsInAtOnce();
    await app.launch(own: plugins, signIn: signIn);

    /// The book page's button when it says [label] and can be tapped.
    Finder primary(String label) => find.descendant(
      of: find.byKey(pluginBookPrimaryKey),
      matching: find.byWidgetPredicate(
        (w) =>
            w is FilledButton &&
            w.onPressed != null &&
            w.child is Text &&
            (w.child! as Text).data == label,
        description: 'the button "$label"',
      ),
    );
    void nothingSpent(String when) {
      expect(store.acquireRequests, isEmpty, reason: 'acquire called $when');
      expect(store.credits, 3, reason: 'credits spent $when');
    }

    // ---- search: the price is on the result
    final result = await _search(
      tester,
      creditTitle,
      creditStoreId,
      creditItemId,
    );
    expect(
      find.descendant(of: result, matching: find.text('1 credit')),
      findsOneWidget,
    );
    _saw('found: "$creditTitle" for 1 credit');

    // ---- the details, and the account it needs
    await tapWhenStill(tester, 'the result', result);
    await _shown(tester, 'the button "Sign in"', primary('Sign in'));
    expect(find.text('$creditTitle, read aloud.'), findsOneWidget);
    expect(find.text('Narrated by Alan Smith'), findsOneWidget);
    expect(signIn.shown, 0, reason: 'nobody asked to sign in yet');
    await tapWhenStill(tester, 'the button "Sign in"', primary('Sign in'));
    await _shown(tester, 'the button "Use 1 credit"', primary('Use 1 credit'));
    expect(
      tester.widget<Text>(find.byKey(pluginBookBalanceKey)).data,
      '3 credits',
    );
    expect(signIn.shown, 1);
    await picture('details');
    _saw('details: "Use 1 credit" after signing in, 3 credits left');

    // ---- the confirmation: no, then yes
    const question = 'Use 1 credit for $creditTitle from $creditStoreName?';
    const balance = 'Your balance: 3 credits. After this: 2 credits.';
    final sheet = find.byKey(spendSheetKey);
    Future<void> openSheet() async {
      await tapWhenStill(
        tester,
        'the button "Use 1 credit"',
        primary('Use 1 credit'),
      );
      await _shown(tester, 'the confirmation', sheet);
      for (final line in [question, balance]) {
        expect(
          find.descendant(of: sheet, matching: find.text(line)),
          findsOneWidget,
          reason: 'the confirmation says "$line"',
        );
      }
    }

    await openSheet();
    await tapWhenStill(tester, 'Cancel', find.byKey(spendCancelKey));
    await until(
      tester,
      'the confirmation is gone after Cancel',
      () =>
          sheet.evaluate().isEmpty &&
          primary('Use 1 credit').evaluate().isNotEmpty,
    );
    nothingSpent('after Cancel');
    expect(await app.downloads(), isEmpty, reason: 'Cancel queues nothing');
    _saw('cancelled: no acquire call, 3 credits left');

    await openSheet();
    await until(
      tester,
      'Confirm can be tapped',
      () =>
          tester.widget<FilledButton>(find.byKey(spendConfirmKey)).onPressed !=
          null,
    );
    await picture('confirmation');
    nothingSpent('while the confirmation was open');
    await tapWhenStill(tester, 'Confirm', find.byKey(spendConfirmKey));
    await until(
      tester,
      'the title is in the download queue',
      () async => (await app.downloads()).isNotEmpty,
    );
    expect(store.acquireRequests, hasLength(1), reason: 'one acquire call');
    expect(store.credits, 2, reason: 'one credit spent');
    _saw('confirmed: one acquire call, 2 credits left');

    // ---- listen while the second file is on its way
    await tapTab(tester, 'Downloads');
    final entry = (await app.downloads()).single;
    final row = find.byKey(downloadRowKey(entry.id));
    Finder inRow(String text) =>
        find.descendant(of: row, matching: find.text(text));
    final play = find.byKey(downloadControlKey(entry.id, 'play'));
    await _shown(tester, 'Play on the download, its first file complete', play);
    expect(await app.books(), isEmpty, reason: 'nothing is handed over yet');
    await tapWhenStill(tester, 'Play on the download', play);
    await _shown(tester, 'the mini player', find.byKey(miniPlayerKey));

    /// Listens until [more] further audio was heard.
    Future<void> listen(String what, Duration more) async {
      final from = app.playback.position;
      await app.listenUntil(
        what,
        () =>
            app.playback.status == PlaybackStatus.playing &&
            app.playback.position >= from + more,
      );
    }

    await listen(
      'two seconds are heard while the download is unfinished',
      const Duration(seconds: 2),
    );
    expect(app.playback.fileIndex, 0);
    expect(app.playback.downloading, isTrue, reason: 'a download is played');
    expect(inRow('Downloading'), findsOneWidget);
    expect(await app.books(), isEmpty, reason: 'no book before the hand-over');
    expect(
      (await app.downloads()).single.state,
      DownloadEntryState.active,
      reason: 'the second file is still held back',
    );
    await picture('listening');
    _saw('listening: the first file plays, no book in the library yet');

    // ---- the rest arrives: the book moves to the library, the sound goes on
    final before = app.playback.position;
    second.release();
    await app.listenUntil(
      'the download is "Added to library"',
      () => inRow('Added to library').evaluate().isNotEmpty,
    );
    await app.listenUntil(
      'the player plays the library copy',
      () => !app.playback.downloading,
    );
    expect(app.playback.error, isNull);
    expect(
      app.playback.position,
      greaterThanOrEqualTo(before),
      reason: 'the listener loses no place',
    );
    await listen(
      'two more seconds are heard from the library copy',
      const Duration(seconds: 2),
    );
    await picture('finished');
    _saw('finished: playback went on from the library copy');

    // ---- one book, one file each, one credit
    final book = (await app.books()).single;
    expect(book.title, creditTitle);
    expect(book.sourceId, creditStoreId);
    expect(app.playback.bookId, book.id);
    expect(app.playback.timeline!.fileCount, lengths.length);
    expect((await app.downloads()).single.state, DownloadEntryState.finished);
    expect(
      [for (final r in world.files.requests) r.path],
      [for (var i = 0; i < lengths.length; i++) CreditStoreWorld.fileName(i)],
      reason: 'every file was fetched once, in order',
    );
    expect(store.acquireRequests, hasLength(1));
    expect(store.charges, hasLength(1));
    expect(store.credits, 2);
    await tapTab(tester, 'Library');
    await _shown(tester, 'the library row', _libraryRow(creditTitle));
    expect(_libraryRow(creditTitle), findsOneWidget);
    _saw('library: "$creditTitle" once, one acquire call, 2 credits left');
    await app.close();
  });
}
