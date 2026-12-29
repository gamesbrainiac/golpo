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
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/plugins/add/add_plugin_screen.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';
import 'package:golpo/features/plugins/add/install_source_controls.dart';
import 'package:golpo/features/plugins/confirm/spend_confirmation_sheet.dart';
import 'package:golpo/features/plugins/detail/plugin_account_card.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/list/plugin_row.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_sheet.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_warning_sheet.dart';
import 'package:golpo/features/search/search_results.dart';
import 'package:golpo/features/search/search_screen.dart';
import 'package:golpo/features/settings/settings_screen.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart' show FilledButton;

import 'e2e/environment.dart';
import 'support/download_journey.dart';
import 'support/mock_store_access.dart';
import 'support/plugin_world.dart';

/// The seeded user (tools/mock-store/seed/users.json), who has 3 credits.
const _user = 'reader';
const _password = 'golpo-test-password';

/// A title every account may buy, with four chapters of a few seconds.
const _item = 'dracula';
const _title = 'Dracula';
const _chapters = ['Chapter 1', 'Chapter 2', 'Chapter 3', 'Chapter 4'];

void _saw(String what) => debugPrint('JOURNEY $what');

void main() {
  testWidgets('install by link, sign in, spend a credit, download, listen', (
    tester,
  ) async {
    final store = MockStoreAccess.ofThisRun();
    final app = await DownloadJourney.start(
      tester,
      fileLength: const Duration(seconds: 6),
      mockStore: store,
    );
    await app.launch();

    Future<void> shown(String what, Finder finder) =>
        until(tester, what, () => finder.evaluate().isNotEmpty);

    /// Taps the button [key], or the one inside it, once it is on.
    Future<void> press(String what, Key key) async {
      final button = find.descendant(
        of: find.byKey(key),
        matching: find.byType(FilledButton),
        matchRoot: true,
      );
      await until(
        tester,
        '$what is on',
        () =>
            button.evaluate().isNotEmpty &&
            tester.widget<FilledButton>(button).onPressed != null,
      );
      await tapWhenStill(tester, what, button);
    }

    /// Scrolls the page [screen], from its top, until [key] is there.
    Future<void> scrollTo(Key key, Finder screen) async {
      await shown('the page with $key', screen);
      final page = find
          .descendant(of: screen, matching: find.byType(Scrollable))
          .first;
      await tester.drag(page, const Offset(0, 5000));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.scrollUntilVisible(find.byKey(key), 200, scrollable: page);
    }

    /// The credits on the account card of the plugin's page, which is open.
    String? credits() {
      final texts = find.descendant(
        of: find.byKey(accountCreditsKey),
        matching: find.byType(Text),
      );
      return texts.evaluate().isEmpty
          ? null
          : tester.widget<Text>(texts.first).data;
    }

    // ---- install by link
    await tapTab(tester, 'Settings');
    await scrollTo(pluginsRowKey, find.byType(SettingsScreen));
    await tapWhenStill(tester, 'Plugins', find.byKey(pluginsRowKey));
    await scrollTo(pluginAddKey, find.byKey(pluginListKey));
    await tapWhenStill(tester, 'Add plugin', find.byKey(pluginAddKey));
    await tapWhenStill(tester, 'the link', find.byKey(installUrlFieldKey));
    await tester.enterText(find.byKey(installUrlFieldKey), mockStorePluginLink);
    FocusManager.instance.primaryFocus?.unfocus();
    await press('Install from link', installUrlButtonKey);
    await until(tester, 'what the plugin asks for', () {
      final said = find.byKey(installResultKey).evaluate();
      if (said.isNotEmpty) {
        fail('not installed: ${(said.first.widget as Text).data}');
      }
      return find.byKey(consentSheetKey).evaluate().isNotEmpty;
    });
    expect(find.text('Install Mock Store?'), findsOneWidget);
    expect(find.byKey(consentWarningKey), findsOneWidget);
    expect(find.byKey(consentAccountWarningKey), findsOneWidget);
    await picture('consent');
    _saw('asked: the consent screen for the link, with both warnings');
    await tapWhenStill(tester, 'the risk', find.byKey(consentRiskKey));
    await press('Install', consentInstallKey);
    await shown('the result', find.byKey(installResultKey));
    expect(
      tester.widget<Text>(find.byKey(installResultKey)).data,
      'Installed Mock Store',
    );
    _saw('installed: Mock Store from its link');

    // ---- sign in on the store's page
    await tapWhenStill(tester, 'Back', find.byKey(addPluginBackKey));
    final row = pluginInfoKey(mockStorePluginId);
    await scrollTo(row, find.byKey(pluginListKey));
    await tapWhenStill(tester, 'the plugin', find.byKey(row));
    await scrollTo(accountSignInKey, find.byKey(detailListKey));
    await tapWhenStill(tester, 'Sign in', find.byKey(accountSignInKey));
    await shown('the sign-in warning', find.byKey(signInWarningKey));
    await press('Continue to sign in', signInWarningContinueKey);
    await shown('the sign-in sheet', find.byKey(signInSheetKey));
    await store.signIn(tester, _user, _password);
    await until(tester, 'the credits', () => credits() != null);
    expect(credits(), '3');
    expect(find.text('Reader Seed'), findsOneWidget);
    await picture('account');
    _saw('signed in: past the warning, 3 credits');

    // ---- search
    await tapTab(tester, 'Search');
    await tapWhenStill(tester, 'the search', find.byKey(searchFieldKey));
    await tester.enterText(find.byKey(searchFieldKey), _title);
    final result = find.byKey(searchResultKey(mockStorePluginId, _item));
    await shown('the search result', result);
    FocusManager.instance.primaryFocus?.unfocus();
    expect(
      find.descendant(of: result, matching: find.text('1 credit')),
      findsOneWidget,
    );
    _saw('found: "$_title" for 1 credit');

    // ---- one credit
    await tapWhenStill(tester, 'the result', result);
    await until(
      tester,
      'the button "Use 1 credit"',
      () => find
          .descendant(
            of: find.byKey(pluginBookPrimaryKey),
            matching: find.text('Use 1 credit'),
          )
          .evaluate()
          .isNotEmpty,
    );
    await press('Use 1 credit', pluginBookPrimaryKey);
    await shown('the confirmation', find.byKey(spendSheetKey));
    for (final line in [
      'Use 1 credit for $_title from Mock Store?',
      'Your balance: 3 credits. After this: 2 credits.',
    ]) {
      expect(find.text(line), findsOneWidget);
    }
    await picture('confirmation');
    await press('Confirm', spendConfirmKey);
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
    expect(book.title, _title);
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
      matching: find.text(_title),
    );
    await shown('the book in the library', inLibrary);
    await picture('library');
    _saw(
      'library: "$_title" once, decrypted, with ${_chapters.length} chapters',
    );

    // ---- play
    await tapWhenStill(tester, 'the book', inLibrary);
    await shown('the player', find.byKey(playerPlayPauseKey));
    await app.listenUntil(
      'one second of the book is played',
      () =>
          app.playback.status == PlaybackStatus.playing &&
          app.playback.position >= const Duration(seconds: 1),
    );
    expect(app.playback.error, isNull);
    expect(app.playback.bookId, book.id);
    await picture('playing');
    _saw('playing: one second of "$_title"');

    // ---- the balance, asked of the store again
    await _leavePlayer(tester);
    await tapTab(tester, 'Settings');
    await scrollTo(accountRefreshKey, find.byKey(detailListKey));
    await tapWhenStill(tester, 'Refresh', find.byKey(accountRefreshKey));
    await until(tester, '2 credits', () => credits() == '2');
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
