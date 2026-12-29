// Device journeys: what a listener sees when the store has a problem, against
// the repository's mock store, which is told to have one (add-reference-plugins
// task 6.5; features/plugin-mock-store/journey.feature).
//
// Six journeys, each with an app that was never opened and a store as it
// starts; all of them install the plugin by its link and sign in first:
//  - the sign-in runs out just before a credit is spent;
//  - the store answers "too many requests", to a search and to a purchase;
//  - the store is slow, and then too slow to wait for;
//  - one file of the book arrives damaged;
//  - the account has no credits;
//  - the store says at the last moment that the credits do not cover it.
// Each checks the words on the screen, that no book and no file of one is left
// in the library, and that a credit is spent once or not at all; where the
// listener can try again, the fault is cleared and they do.
//
// Real and not real: as in mock_store_journey_test.dart. The faults are the
// store's own; support/store_faults.dart says how a journey asks for one.
//
// On the host they run through `app/test/e2e/`, one file for each: a process
// has one test binding.
@Timeout(Duration(minutes: 5))
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';
import 'package:golpo/features/downloads/downloads_row_keys.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/plugins/confirm/spend_confirmation_sheet.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_sheet.dart';
import 'package:golpo/features/search/search_results.dart';
import 'package:golpo_core/golpo_core.dart';

import 'e2e/environment.dart';
import 'support/mock_store_access.dart';
import 'support/mock_store_journey.dart';
import 'support/plugin_world.dart';

void _saw(String what) => debugPrint('JOURNEY $what');

const _balance = 'Your balance: 3 credits. After this: 2 credits.';

/// Golpo reads the balance right before it spends a credit; that request is
/// the first one to meet the fault, so the purchase is never sent.
const _nothingSpent =
    'Nothing was spent: your credit balance could not be checked. Try again.';
final Finder _retrySearch = find.byKey(searchRetryKey(mockStorePluginId));

void main() {
  expiredToken();
  rateLimit();
  slowStore();
  corruptFile();
  noCredits();
  refusedCredit();
}

/// Installs the plugin and signs the account with 3 credits in.
Future<MockStoreJourney> _reader(WidgetTester tester) async {
  final it = await MockStoreJourney.start(tester);
  await it.install();
  await it.signIn('reader', name: 'Reader Seed', credits: '3');
  return it;
}

/// Finds the book, opens it and taps "Use 1 credit"; the question is open.
Future<void> _toTheQuestion(MockStoreJourney it) async {
  await it.search();
  await it.openResult();
  await it.askToSpend();
  expect(find.text(_balance), findsOneWidget);
}

/// The book has arrived, once, and one credit is gone.
Future<void> _endsWithTheBook(MockStoreJourney it) async {
  await it.bookArrives();
  await tapTab(it.tester, 'Library');
  final row = find.descendant(
    of: find.byType(BookRow),
    matching: find.text(bookTitle),
  );
  await it.shown('the book in the library', row);
  expect(row, findsOneWidget);
  await it.balanceIs('2');
  _saw('end: one book, 2 credits left');
  report('one book, credits of the store account: 3 before, 2 after');
  await it.app.close();
}

void expiredToken() => testWidgets(
  'the sign-in runs out before a credit is spent',
  (tester) async {
    final it = await _reader(tester);
    await _toTheQuestion(it);
    await it.faults.set('expired-token');
    await it.confirm();
    // Nobody is asked to sign in, on the way or at the end.
    await until(tester, 'the title is in the download queue', () async {
      expect(find.byKey(signInSheetKey), findsNothing);
      expect(find.text('Sign in'), findsNothing);
      return (await it.app.downloads()).isNotEmpty;
    });
    await picture('renewed');
    _saw('renewed: the purchase went on, no sign-in was asked for');
    await _endsWithTheBook(it);
  },
);

void rateLimit() => testWidgets('the store asks to wait', (tester) async {
  final it = await _reader(tester);

  // ---- a search
  await it.faults.set('rate-limit');
  await it.search();
  await it.reads('Try again in 10 seconds');
  expect(it.isOn(searchRetryKey(mockStorePluginId)), isFalse);
  await picture('search');
  _saw('search: "Try again in 10 seconds", the button is off');
  await it.faults.clear();
  await it.press('Try again', searchRetryKey(mockStorePluginId));
  await it.shown('the search result', it.result);
  _saw('search again: found after the wait');

  // ---- a purchase
  await it.openResult();
  await it.askToSpend();
  await it.faults.set('rate-limit');
  await it.confirm();
  await it.reads(_nothingSpent);
  await picture('purchase');
  await it.nothingInLibrary();
  expect(await it.app.downloads(), isEmpty);
  _saw('purchase: "$_nothingSpent"');
  await it.faults.clear();
  // The screen says how long the store asked to wait, and "Try again" is off
  // until then: Golpo itself does not ask the store again meanwhile.
  await it.reads('Try again in 10 seconds');
  expect(it.isOn(pluginBookRetryKey), isFalse);
  _saw('purchase: "Try again in 10 seconds", the button is off');
  await until(
    tester,
    'the wait that the store asked for is over',
    () => it.isOn(pluginBookRetryKey),
  );
  await it.press('Try again', pluginBookRetryKey);
  await it.shown('the confirmation again', find.byKey(spendSheetKey));
  expect(find.text(_balance), findsOneWidget, reason: 'nothing was spent');
  await it.confirm();
  await _endsWithTheBook(it);
});

void slowStore() => testWidgets('the store is slow, then too slow', (
  tester,
) async {
  final it = await _reader(tester);

  // ---- slow: worth waiting for
  await it.faults.set('slow');
  final watch = Stopwatch()..start();
  await it.search();
  await it.reads('Searching');
  await until(tester, 'the search result', () {
    expect(_retrySearch, findsNothing, reason: 'a slow answer is no failure');
    return it.result.evaluate().isNotEmpty;
  });
  expect(watch.elapsed, greaterThan(const Duration(seconds: 3)));
  _saw('slow: "Searching" until the answer came');
  await it.faults.clear();

  // ---- too slow, with a credit on the way
  await it.openResult();
  await it.askToSpend();
  await it.faults.set('too-slow');
  await it.confirm();
  await it.reads(_nothingSpent, limit: const Duration(minutes: 2));
  await picture('purchase');
  await it.nothingInLibrary();
  expect(await it.app.downloads(), isEmpty);
  _saw('too slow: "$_nothingSpent"');

  // ---- too slow, a search
  await tapWhenStill(tester, 'Back', find.byKey(pluginBookBackKey));
  await tapWhenStill(tester, 'Refresh', find.byTooltip('Refresh results'));
  await it.reads('Mock Store could not be searched');
  await picture('search');
  _saw('search: "Mock Store could not be searched", with "Try again"');
  await it.faults.clear();
  await it.press('Try again', searchRetryKey(mockStorePluginId));
  await it.shown('the search result', it.result);

  // ---- and once more
  await it.openResult();
  await it.askToSpend();
  expect(find.text(_balance), findsOneWidget, reason: 'nothing was spent');
  await it.confirm();
  await _endsWithTheBook(it);
});

void corruptFile() => testWidgets('a file arrives damaged', (tester) async {
  final it = await _reader(tester);
  await _toTheQuestion(it);
  await it.faults.set('corrupt-file');
  await it.confirm();
  await until(
    tester,
    'the title is in the download queue',
    () async => (await it.app.downloads()).isNotEmpty,
  );
  final entry = (await it.app.downloads()).single;
  await tapTab(tester, 'Downloads');
  final row = find.byKey(downloadRowKey(entry.id));
  final retry = find.byKey(downloadControlKey(entry.id, 'retry'));
  await it.shown(
    '"Retry" on the download',
    retry,
    limit: const Duration(minutes: 2),
  );
  expect(
    find.descendant(
      of: row,
      matching: find.text(
        'The file did not match what the source promised, so it was not kept.',
      ),
    ),
    findsOneWidget,
  );
  expect(
    find.descendant(of: retry, matching: find.text('Retry')),
    findsOneWidget,
  );
  final stopped = (await it.app.downloads()).single;
  expect(stopped.state, DownloadEntryState.needsAttention);
  await picture('damaged');
  await it.nothingInLibrary();
  _saw('damaged: refused by its digest, no book, "Retry" is offered');
  await it.faults.clear();
  await tapWhenStill(tester, 'Retry', retry);
  await _endsWithTheBook(it);
});

void noCredits() => testWidgets('the account has no credits', (tester) async {
  final it = await MockStoreJourney.start(tester);
  await it.install();
  await it.signIn('empty', name: 'Empty Seed', credits: '0');
  await it.search();
  await it.openResult();
  await it.reads('You have 0 credits');
  expect(find.byKey(pluginBookPrimaryKey), findsNothing);
  expect(find.textContaining('Use 1 credit'), findsNothing);
  await picture('explained');
  await it.nothingInLibrary();
  expect(await it.app.downloads(), isEmpty);
  _saw('no credits: "You have 0 credits", nothing to tap, no title added');
  await it.app.close();
});

void refusedCredit() => testWidgets('the store refuses the credit', (
  tester,
) async {
  final it = await _reader(tester);
  await _toTheQuestion(it);
  await it.faults.set('insufficient-credit');
  await it.confirm();
  await it.reads("You can't get this title with this account");
  await it.shown(
    "the store's reason",
    find.textContaining('does not have enough credits: nothing was charged'),
  );
  await picture('refused');
  await it.nothingInLibrary();
  expect(await it.app.downloads(), isEmpty);
  await it.balanceIs('3');
  _saw('refused: the reason is shown, no title added, 3 credits left');
  await it.app.close();
});
