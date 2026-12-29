// Device journey: a store's whole way to a book, against the repository's mock
// store (add-reference-plugins task 6.4;
// features/plugin-mock-store/journey.feature).
//
// Through the app's own screens: install the store's plugin by its link and
// accept the warnings about an unknown publisher, sign in on the store's page,
// search, spend one credit, download, find the book with its chapters in the
// library, play it, and read the new balance from the store.
//
// Real on the emulator (`make e2e-android TARGET=emulator`): everything the
// app does. The store is the real service on the computer; the plugin, its
// link install, sign-in, account, purchase and licence calls, Android's name
// lookup, HTTPS on port 443 with the development CA, the web view with the
// store's page, Android's download engine, the decryption and the check of
// every file, the library, the secure storage, and the player at volume zero.
//
// Not real:
//  - fingers and keyboard on the sign-in page: its two fields are filled and
//    its button is pressed by a script (support/mock_store_access.dart);
//  - audio focus and the media notification are left out;
//  - the audio is silence, encrypted for this purchase.
//
// Each step prints one line, "JOURNEY <step>: <what was seen>"; the feature
// file's steps read them, and the first one missing is the step that failed.
//
// On the host it runs through `app/test/e2e/`, which starts the same store;
// what is replaced there is in support/mock_store_access.dart, and in
// support/download_journey.dart the download engine and the player.
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo_core/golpo_core.dart';

import 'e2e/environment.dart';
import 'support/mock_store_access.dart';
import 'support/mock_store_journey.dart';
import 'support/plugin_world.dart';

const _chapters = ['Chapter 1', 'Chapter 2', 'Chapter 3', 'Chapter 4'];

void _saw(String what) => debugPrint('JOURNEY $what');

void main() {
  testWidgets('install by link, sign in, spend a credit, download, listen', (
    tester,
  ) async {
    final it = await MockStoreJourney.start(tester);
    final app = it.app;
    await it.install();
    await it.signIn('reader', name: 'Reader Seed', credits: '3');
    await picture('account');
    _saw('signed in: past the warning, 3 credits');
    await it.search();
    await it.shown('the search result', it.result);
    expect(
      find.descendant(of: it.result, matching: find.text('1 credit')),
      findsOneWidget,
    );
    _saw('found: "$bookTitle" for 1 credit');

    // ---- one credit
    await it.openResult();
    await it.askToSpend();
    for (final line in [
      'Use 1 credit for $bookTitle from Mock Store?',
      'Your balance: 3 credits. After this: 2 credits.',
    ]) {
      expect(find.text(line), findsOneWidget);
    }
    await picture('confirmation');
    await it.confirm();
    _saw('confirmed: 3 credits before, 2 after');

    // ---- downloaded, decrypted, in the library
    var books = const <LibraryBook>[];
    var last = '';
    await until(tester, 'the library has the book', () async {
      books = await app.books();
      final now = [
        for (final d in await app.downloads())
          '${d.state.name}${d.stateReason == null ? '' : ' (${d.stateReason})'}',
      ].join(', ');
      if (now != last) debugPrint('  download: ${last = now}');
      return books.isNotEmpty;
    }, limit: const Duration(seconds: 120));
    final book = books.single;
    expect(book.title, bookTitle);
    expect(book.sourceId, mockStorePluginId);
    final details = (await tester.runAsync(
      () async =>
          (await app.container.read(libraryRepositoryProvider.future))
              .getBook(book.id),
    ))!;
    expect([for (final c in details.chapters) c.title], _chapters);
    expect(details.files, hasLength(_chapters.length));
    final folder =
        '${app.root.path}/${ImportLayout.bookDirectory(book.id).value}';
    for (final file in details.files) {
      // Every file of the store begins with this tag (its audio.ts); what it
      // sends is encrypted and looks random.
      final start = File('$folder/${file.relativePath}')
          .readAsBytesSync()
          .sublist(0, 3);
      expect(latin1.decode(start), 'ID3', reason: '${file.index} is no MP3');
    }
    await tapTab(tester, 'Library');
    final inLibrary = find.descendant(
      of: find.byType(BookRow),
      matching: find.text(bookTitle),
    );
    await it.shown('the book in the library', inLibrary);
    await picture('library');
    _saw(
      'library: "$bookTitle" once, decrypted, with ${_chapters.length} chapters',
    );

    // ---- play
    await tapWhenStill(tester, 'the book', inLibrary);
    await it.shown('the player', find.byKey(playerPlayPauseKey));
    await app.listenUntil(
      'one second of the book is played',
      () =>
          app.playback.status == PlaybackStatus.playing &&
          app.playback.position >= const Duration(seconds: 1),
    );
    expect(app.playback.error, isNull);
    expect(app.playback.bookId, book.id);
    await picture('playing');
    _saw('playing: one second of "$bookTitle"');

    // ---- the balance, asked of the store again
    await _leavePlayer(tester);
    await it.balanceIs('2');
    await picture('balance');
    _saw('balance: 2 credits');
    report('credits of the store account: 3 before, 2 after');
    await app.close();
  });
}

/// Closes the full-screen player, which covers the tabs.
Future<void> _leavePlayer(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await until(
    tester,
    'the mini player',
    () => find.byKey(miniPlayerKey).evaluate().isNotEmpty,
  );
}
