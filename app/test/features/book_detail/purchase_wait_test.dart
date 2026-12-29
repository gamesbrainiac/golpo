// A store that asks to wait during a purchase (task SRD-425 of
// add-search-and-downloads; spec "A store that asks to wait is said so"):
// the screen says how long, "Try again" is off until then, nothing is sent
// meanwhile, and "Try again" asks for a NEW confirmation: no approval is
// ever reused. The clock is the scenario's fake one; nothing really waits.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';
import 'package:golpo/features/plugins/confirm/spend_confirmation_sheet.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/book_detail_harness.dart';
import '../../support/search_a11y_harness.dart';

const _busy = 'The plugin is busy. Try again in a moment.';
const _notChecked =
    'Nothing was spent: your credit balance could not be checked. Try again.';

Future<void> _spendRefusedWith(
  WidgetTester tester,
  AcquireAnswer answer,
) async {
  bookScenario
    ..details = draculaDetails(availability: const CreditAvailability(1))
    ..account = const AcquisitionAccount.signedIn(balance: 5);
  await openBookFromSearch(tester);
  bookScenario.ports.acquire.handler = (_) async => answer;
  await tester.tap(find.byKey(pluginBookPrimaryKey));
  await tester.pumpAndSettle();
  await tester.pump(spendConfirmArmDelay);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(spendConfirmKey));
  await tester.pumpAndSettle();
}

FilledButton _retry(WidgetTester tester) => tester.widget<FilledButton>(
  find.descendant(
    of: find.byKey(pluginBookRetryKey),
    matching: find.byType(FilledButton),
  ),
);

void main() {
  testWidgets('the store says to wait 40 seconds: the screen says so, Try '
      'again is off, then it asks for a new confirmation', (tester) async {
    recordAnnouncements(tester);
    await _spendRefusedWith(
      tester,
      const AcquireRejected('rate-limited', retryAfterSeconds: 40),
    );
    expect(find.text(_busy), findsOneWidget);
    expect(find.text('Try again in 40 seconds'), findsOneWidget);
    expect(_retry(tester).onPressed, isNull);
    expect(bookScenario.ports.acquire.calls, hasLength(1));

    // Time passes: the text stays (it is not a countdown), nothing is sent,
    // the screen reader is not told again.
    bookScenario.clock.advance(const Duration(seconds: 39));
    await tester.pump();
    expect(_retry(tester).onPressed, isNull);
    expect(find.text('Try again in 40 seconds'), findsOneWidget);
    expect(bookScenario.ports.acquire.calls, hasLength(1));
    expect(
      searchA11y.said.where((s) => s.$1.contains('Try again in')),
      hasLength(1),
      reason: 'said once',
    );

    bookScenario.clock.advance(const Duration(seconds: 1));
    await tester.pump();
    expect(_retry(tester).onPressed, isNotNull);
    expect(bookScenario.ports.acquire.calls, hasLength(1));

    await tester.tap(find.byKey(pluginBookRetryKey));
    await tester.pumpAndSettle();
    expect(find.byKey(spendSheetKey), findsOneWidget, reason: 'asks anew');
    expect(bookScenario.ports.acquire.calls, hasLength(1), reason: 'no reuse');
  });

  testWidgets('the balance read before the spend was told to wait: the wait '
      'is said beside the line that nothing was spent', (tester) async {
    await _spendRefusedWith(
      tester,
      const AcquireNotSent(
        'unavailable',
        reason: 'balance-unavailable',
        retryAfterSeconds: 10,
      ),
    );
    expect(find.text(_notChecked), findsOneWidget);
    expect(find.text('Try again in 10 seconds'), findsOneWidget);
    expect(_retry(tester).onPressed, isNull);
    bookScenario.clock.advance(const Duration(seconds: 10));
    await tester.pump();
    expect(_retry(tester).onPressed, isNotNull);
  });

  testWidgets('a long wait is said in minutes', (tester) async {
    await _spendRefusedWith(
      tester,
      const AcquireRejected('rate-limited', retryAfterSeconds: 600),
    );
    expect(find.text('Try again in 10 minutes'), findsOneWidget);
    expect(_retry(tester).onPressed, isNull);
  });

  for (final (name, asked) in [
    ('no waiting time', null),
    ('a waiting time of zero', 0),
    ('a negative waiting time', -3),
    ('an absurd waiting time', 99999999),
  ]) {
    testWidgets('$name: the text stays as it was and Try again is on', (
      tester,
    ) async {
      await _spendRefusedWith(
        tester,
        AcquireRejected('rate-limited', retryAfterSeconds: asked),
      );
      expect(find.text(_busy), findsOneWidget);
      expect(
        find.textContaining(RegExp(r'Try again in (\d|a minute)')),
        findsNothing,
      );
      expect(_retry(tester).onPressed, isNotNull);
    });
  }
}
