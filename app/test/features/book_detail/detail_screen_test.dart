import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';
import 'package:golpo/features/plugins/confirm/spend_confirmation_sheet.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/book_detail_harness.dart';
import '../../support/search_harness.dart';

void main() {
  PluginBookDetails full() => draculaDetails(
    narrators: const ['Alex Clarke'],
    durationSeconds: 12 * 3600,
    description: 'A <b>count</b> in Transylvania.',
    sizeBytes: 50 * 1024 * 1024,
    chapters: [
      for (var i = 1; i <= 24; i++)
        PluginChapter(title: i == 1 ? '<b>Book One</b>' : 'Chapter $i'),
    ],
  );

  testWidgets('shows header, details, size, chapters and the credit action', (
    tester,
  ) async {
    bookScenario.details = full();
    await openBookFromSearch(tester);
    expect(find.text('Dracula'), findsWidgets);
    expect(find.text('Bram Stoker'), findsWidgets);
    expect(find.text('Narrated by Alex Clarke'), findsOneWidget);
    expect(find.text('12 h'), findsOneWidget);
    expect(find.text('Size 50 MB'), findsOneWidget);
    expect(find.text('A <b>count</b> in Transylvania.'), findsOneWidget);
    expect(find.text('<b>Book One</b>'), findsOneWidget);
    expect(find.text('Use 1 credit'), findsOneWidget);
    expect(find.text('5 credits'), findsOneWidget);
    expect(find.text('Updated just now'), findsOneWidget);
  });

  testWidgets('chapters are bounded to ten until asked for', (tester) async {
    bookScenario.details = full();
    await openBookFromSearch(tester);
    await tester.scrollUntilVisible(
      find.byKey(pluginBookChaptersToggleKey),
      200,
    );
    expect(find.text('Chapter 10'), findsOneWidget);
    expect(find.text('Chapter 11'), findsNothing);
    await tester.tap(find.byKey(pluginBookChaptersToggleKey));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Chapter 24'), 200);
    expect(find.text('Chapter 24'), findsOneWidget);
  });

  testWidgets('absent optional fields leave no heading', (tester) async {
    bookScenario.details = draculaDetails(title: 'Bare Tale');
    await openBookFromSearch(tester);
    expect(find.textContaining('Narrated'), findsNothing);
    expect(find.text('Description'), findsNothing);
    expect(find.textContaining('Chapters'), findsNothing);
  });

  testWidgets('a plugin without an account shows no account area', (
    tester,
  ) async {
    bookScenario
      ..details = draculaDetails(
        availability: const FreeAvailability(),
        methods: const [AcquireMethod.free],
      )
      ..account = const AcquisitionAccount.none();
    await openBookFromSearch(tester);
    expect(find.byKey(pluginBookAccountKey), findsNothing);
    expect(find.text('Download'), findsOneWidget);
  });

  testWidgets(
    'signed out: sign in line, no credit action; sign in hands over',
    (tester) async {
      bookScenario
        ..details = draculaDetails()
        ..account = const AcquisitionAccount.signedOut();
      await openBookFromSearch(tester);
      expect(find.text('Sign in to Mock Store'), findsOneWidget);
      expect(find.textContaining('Use '), findsNothing);
      await tester.tap(find.byKey(pluginBookPrimaryKey));
      await tester.pumpAndSettle();
      expect(bookScenario.ports.signIn.calls, 1);
    },
  );

  testWidgets('the header shows at once while details load', (tester) async {
    bookScenario
      ..details = draculaDetails()
      ..holdDetails();
    await openBookFromSearch(tester);
    expect(find.text('Dracula'), findsWidgets);
    expect(find.text('Bram Stoker'), findsWidgets);
    expect(find.byKey(pluginBookLoadingKey), findsOneWidget);
    bookScenario.releaseDetails();
    await tester.pumpAndSettle();
    expect(find.byKey(pluginBookLoadingKey), findsNothing);
  });

  testWidgets('a network failure keeps the header and retries', (tester) async {
    bookScenario
      ..details = draculaDetails()
      ..detailsError = const AcquisitionCallError('network');
    await openBookFromSearch(tester);
    expect(find.textContaining('Mock Store: Could not reach'), findsOneWidget);
    expect(find.text('Dracula'), findsWidgets);
    bookScenario.detailsError = null;
    await tester.tap(find.byKey(pluginBookRetryKey));
    await tester.pumpAndSettle();
    expect(find.text('Use 1 credit'), findsOneWidget);
  });

  testWidgets('offline: no call, retry once back online', (tester) async {
    bookScenario.details = draculaDetails();
    searchScenario.connectivity.isOnline = true;
    bookScenario.connectivity.isOnline = false;
    await openBookFromSearch(tester);
    expect(bookScenario.detailsCalls, 0);
    expect(find.textContaining('Connect to see details'), findsOneWidget);
    bookScenario.connectivity.isOnline = true;
    await tester.tap(find.byKey(pluginBookRetryKey));
    await tester.pumpAndSettle();
    expect(find.text('Use 1 credit'), findsOneWidget);
  });

  testWidgets('rate limited: Try again is off until the wait passes', (
    tester,
  ) async {
    bookScenario
      ..details = draculaDetails()
      ..detailsError = const AcquisitionCallError(
        'rate-limited',
        retryAfterSeconds: 30,
      );
    await openBookFromSearch(tester);
    FilledButton retry() => tester.widget<FilledButton>(
      find.descendant(
        of: find.byKey(pluginBookRetryKey),
        matching: find.byType(FilledButton),
      ),
    );
    expect(retry().onPressed, isNull);
    expect(find.text('Try again in 30 seconds'), findsOneWidget);
    bookScenario.clock.advance(const Duration(seconds: 30));
    await tester.pump();
    expect(retry().onPressed, isNotNull);
  });

  testWidgets('tapping the credit action opens the confirmation and spends '
      'nothing', (tester) async {
    bookScenario.details = draculaDetails();
    await openBookFromSearch(tester);
    await tester.tap(find.byKey(pluginBookPrimaryKey));
    await tester.pumpAndSettle();
    expect(find.byKey(spendSheetKey), findsOneWidget);
    expect(bookScenario.ports.acquire.calls, isEmpty);
  });

  testWidgets('actions are labelled and at least 44 points', (tester) async {
    bookScenario.details = full();
    await openBookFromSearch(tester);
    for (final key in [pluginBookBackKey, pluginBookPrimaryKey]) {
      final size = tester.getSize(find.byKey(key));
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
    }
  });
}
