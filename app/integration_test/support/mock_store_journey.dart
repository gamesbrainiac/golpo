// The steps that the journeys against the mock store share, each through the
// app's own screens: install the store's plugin by its link, sign in, search,
// spend a credit, read the balance.
library;

import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';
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

import '../e2e/environment.dart';
import 'download_journey.dart';
import 'mock_store_access.dart';
import 'plugin_world.dart';
import 'store_faults.dart';

/// The password of every seeded user (tools/mock-store/seed/users.json).
const _password = 'golpo-test-password';

/// A title every account may buy, with four chapters of a few seconds.
const _item = 'dracula';
const bookTitle = 'Dracula';

final class MockStoreJourney {
  MockStoreJourney._(this.tester, this._store, this.app);

  /// Starts the app, which knows no plugin of the store yet.
  static Future<MockStoreJourney> start(WidgetTester tester) async {
    final store = MockStoreAccess.ofThisRun();
    final app = await DownloadJourney.start(
      tester,
      fileLength: const Duration(seconds: 6),
      mockStore: store,
    );
    await app.launch();
    return MockStoreJourney._(tester, store, app);
  }

  final WidgetTester tester;
  final MockStoreAccess _store;
  final DownloadJourney app;
  late final faults = StoreFaults(tester);

  Future<void> shown(
    String what,
    Finder finder, {
    Duration limit = const Duration(seconds: 60),
  }) => until(tester, what, () => finder.evaluate().isNotEmpty, limit: limit);

  /// Waits for exactly this text on the screen; names what is there instead.
  Future<void> reads(
    String text, {
    Duration limit = const Duration(minutes: 1),
  }) async {
    try {
      await shown('"$text"', find.text(text), limit: limit);
    } on TestFailure {
      final there = [
        for (final e in find.byType(Text).evaluate()) ?(e.widget as Text).data,
      ];
      debugPrint('gave up waiting; on the screen: ${there.join(' | ')}');
      rethrow;
    }
  }

  Finder _button(Key key) => find.descendant(
    of: find.byKey(key),
    matching: find.byType(FilledButton),
    matchRoot: true,
  );

  /// Whether the button [key], or the one inside it, is there and takes taps.
  bool isOn(Key key) =>
      _button(key).evaluate().isNotEmpty &&
      tester.widget<FilledButton>(_button(key)).onPressed != null;

  /// Taps the button [key], or the one inside it, once it is on.
  Future<void> press(String what, Key key) async {
    await until(tester, '$what is on', () => isOn(key));
    await tapWhenStill(tester, what, _button(key));
  }

  /// Scrolls the page [screen], from its top, until [key] is there.
  Future<void> scrollTo(Key key, Finder screen) async {
    await shown('the page with $key', screen);
    final lists = find.descendant(
      of: screen,
      matching: find.byType(Scrollable),
    );
    // A page that still loads shows a spinner and has no list yet.
    await shown('the list with $key', lists);
    final page = lists.first;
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

  /// Installs the store's plugin by its link, past both warnings.
  Future<void> install() async {
    await tapTab(tester, 'Settings');
    await scrollTo(pluginsRowKey, find.byType(SettingsScreen));
    await tapWhenStill(tester, 'Plugins', find.byKey(pluginsRowKey));
    await scrollTo(pluginAddKey, find.byKey(pluginListKey));
    await tapWhenStill(tester, 'Add plugin', find.byKey(pluginAddKey));
    await scrollTo(installUrlFieldKey, find.byType(AddPluginScreen));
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
    debugPrint(
      'JOURNEY asked: the consent screen for the link, with both warnings',
    );
    await tapWhenStill(tester, 'the risk', find.byKey(consentRiskKey));
    await press('Install', consentInstallKey);
    await shown('the result', find.byKey(installResultKey));
    expect(
      tester.widget<Text>(find.byKey(installResultKey)).data,
      'Installed Mock Store',
    );
    debugPrint('JOURNEY installed: Mock Store from its link');
  }

  /// Signs the seeded [user] in on the store's page, after [install].
  Future<void> signIn(
    String user, {
    required String name,
    required String credits,
  }) async {
    await tapWhenStill(tester, 'Back', find.byKey(addPluginBackKey));
    final row = pluginInfoKey(mockStorePluginId);
    await scrollTo(row, find.byKey(pluginListKey));
    await tapWhenStill(tester, 'the plugin', find.byKey(row));
    await scrollTo(accountSignInKey, find.byKey(detailListKey));
    await tapWhenStill(tester, 'Sign in', find.byKey(accountSignInKey));
    await shown('the sign-in warning', find.byKey(signInWarningKey));
    await press('Continue to sign in', signInWarningContinueKey);
    await shown('the sign-in sheet', find.byKey(signInSheetKey));
    await _store.signIn(tester, user, _password);
    await until(tester, 'the credits', () => this.credits() != null);
    expect(this.credits(), credits);
    expect(find.text(name), findsOneWidget);
  }

  final Finder result = find.byKey(searchResultKey(mockStorePluginId, _item));

  /// Types the book's title into the Search tab.
  Future<void> search() async {
    await tapTab(tester, 'Search');
    await tapWhenStill(tester, 'the search', find.byKey(searchFieldKey));
    await tester.enterText(find.byKey(searchFieldKey), bookTitle);
    // Until the store is asked the plugins wait for the end of the typing.
    await until(
      tester,
      'the store is asked',
      () =>
          find.byKey(searchWaitingLineKey).evaluate().isEmpty &&
          find
              .byKey(searchSectionHeaderKey(mockStorePluginId))
              .evaluate()
              .isNotEmpty,
    );
    FocusManager.instance.primaryFocus?.unfocus();
  }

  Future<void> openResult() async {
    await tapWhenStill(tester, 'the result', result);
    await shown('the page of the book', find.byKey(pluginBookBackKey));
  }

  /// Taps "Use 1 credit" on the page of the book and waits for the question.
  Future<void> askToSpend() async {
    await shown(
      'the button "Use 1 credit"',
      find.descendant(
        of: find.byKey(pluginBookPrimaryKey),
        matching: find.text('Use 1 credit'),
      ),
    );
    await press('Use 1 credit', pluginBookPrimaryKey);
    await shown('the confirmation', find.byKey(spendSheetKey));
  }

  Future<void> confirm() => press('Confirm', spendConfirmKey);

  /// Asks the store for the balance on the plugin's page, which was left open
  /// in the Settings tab, until it says [credits].
  Future<void> balanceIs(String credits) async {
    await tapTab(tester, 'Settings');
    await scrollTo(accountRefreshKey, find.byKey(detailListKey));
    await tapWhenStill(tester, 'Refresh', find.byKey(accountRefreshKey));
    await until(tester, '$credits credits', () => this.credits() == credits);
  }

  /// Fails unless the library is as it was before the store was asked: no
  /// book, and no file or folder of one.
  Future<void> nothingInLibrary() async {
    expect(await app.books(), isEmpty, reason: 'no book in the library');
    final books = Directory('${app.root.path}/${ImportLayout.booksDirectory}');
    expect(
      books.existsSync() ? books.listSync() : const <Object>[],
      isEmpty,
      reason: 'no file of a book in the library',
    );
  }

  /// Waits for the book in the library: one book, one download.
  Future<LibraryBook> bookArrives() async {
    var books = const <LibraryBook>[];
    await until(tester, 'the library has the book', () async {
      books = await app.books();
      return books.isNotEmpty;
    }, limit: const Duration(seconds: 120));
    expect(books.single.title, bookTitle);
    expect(books.single.sourceId, mockStorePluginId);
    expect(await app.downloads(), hasLength(1));
    return books.single;
  }
}
