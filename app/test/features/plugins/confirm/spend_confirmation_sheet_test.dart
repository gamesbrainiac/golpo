// The spend confirmation sheet and its controller (task 4.6; spec
// "Host-confirmed acquisition", "Confirmation sheet is accessible"; design
// D8): a SpendConfirmation comes only from a tap on the confirm button.
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/confirm/spend_confirmation_controller.dart';
import 'package:golpo/features/plugins/confirm/spend_confirmation_sheet.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

const _openKey = ValueKey('open-sheet');

final _now = DateTime.utc(2026, 12, 10, 12);

SpendOffer _offer({int credits = 1, String title = 'Dracula'}) =>
    SpendOffer.fromDetails(
      'mock.store',
      PluginBookDetails(
        item: PluginBookItem(
          id: 'B001',
          title: title,
          authors: const ['Bram Stoker'],
          availability: CreditAvailability(credits),
        ),
        acquireMethods: const [AcquireMethod.credit],
      ),
    )!;

/// What the screen under test received from [SpendConfirmationController
/// .confirm], one entry per completed call.
final class _Results {
  final list = <SpendConfirmation?>[];
}

/// Pumps a screen whose button asks [controller] to confirm [offer].
Future<_Results> _pump(
  WidgetTester tester,
  SpendConfirmationController controller, {
  SpendOffer? offer,
  String? trustLabel = 'Unverified',
  int? creditBalance = 3,
  double textScale = 1,
  Size size = const Size(390, 844),
  bool dark = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final results = _Results();
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? GolpoTheme.dark() : GolpoTheme.light(),
      debugShowCheckedModeBanner: false,
      builder: (context, page) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: page!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              key: _openKey,
              onPressed: () async {
                results.list.add(
                  await controller.confirm(
                    context,
                    offer: offer ?? _offer(),
                    pluginName: 'Mock Store',
                    trustLabel: trustLabel,
                    creditBalance: creditBalance,
                  ),
                );
              },
              child: const Text('Get'),
            ),
          ),
        ),
      ),
    ),
  );
  return results;
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.byKey(_openKey));
  await tester.pumpAndSettle();
  expect(find.byKey(spendSheetKey), findsOneWidget);
}

/// Opens the sheet and waits until the confirm button is armed.
Future<void> _openArmed(WidgetTester tester) async {
  await _open(tester);
  await tester.pump(spendConfirmArmDelay);
  await tester.pumpAndSettle();
}

SpendConfirmationController _controller() =>
    SpendConfirmationController(SpendConfirmationIssuer(now: () => _now));

void main() {
  group('the confirmation comes only from the confirm button', () {
    testWidgets('confirm returns one confirmation bound to the offer', (
      tester,
    ) async {
      final results = await _pump(tester, _controller());
      await _openArmed(tester);
      await tester.tap(find.byKey(spendConfirmKey));
      await tester.pumpAndSettle();
      expect(find.byKey(spendSheetKey), findsNothing);
      final c = results.list.single!;
      expect(c.pluginId, 'mock.store');
      expect(c.bookId, 'B001');
      expect(c.title, 'Dracula');
      expect(c.credits, 1);
      expect(c.method, AcquireMethod.credit);
      expect(c.issuedAt, _now);
      expect(c.isSpent, isFalse);
    });

    testWidgets('Cancel returns nothing', (tester) async {
      final results = await _pump(tester, _controller());
      await _openArmed(tester);
      await tester.tap(find.byKey(spendCancelKey));
      await tester.pumpAndSettle();
      expect(results.list, [null]);
    });

    testWidgets('a barrier tap returns nothing', (tester) async {
      final results = await _pump(tester, _controller());
      await _openArmed(tester);
      await tester.tapAt(const Offset(195, 20));
      await tester.pumpAndSettle();
      expect(find.byKey(spendSheetKey), findsNothing);
      expect(results.list, [null]);
    });

    testWidgets('back returns nothing', (tester) async {
      final results = await _pump(tester, _controller());
      await _openArmed(tester);
      final handled = await tester.binding.handlePopRoute();
      expect(handled, isTrue);
      await tester.pumpAndSettle();
      expect(find.byKey(spendSheetKey), findsNothing);
      expect(results.list, [null]);
    });

    testWidgets('a swipe down returns nothing', (tester) async {
      final results = await _pump(tester, _controller());
      await _openArmed(tester);
      await tester.fling(find.byKey(spendSheetKey), const Offset(0, 600), 2000);
      await tester.pumpAndSettle();
      expect(find.byKey(spendSheetKey), findsNothing);
      expect(results.list, [null]);
    });

    for (final state in [AppLifecycleState.hidden, AppLifecycleState.paused]) {
      testWidgets('the app going to the background (${state.name}) closes '
          'the sheet and returns nothing', (tester) async {
        final results = await _pump(tester, _controller());
        await _openArmed(tester);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        if (state == AppLifecycleState.paused) {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.paused,
          );
        }
        // Frames stop while the app is in the background; the sheet was
        // closed then, and is gone when the user comes back.
        await tester.pump();
        expect(results.list, [null]);
        if (state == AppLifecycleState.paused) {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.hidden,
          );
        }
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(spendSheetKey), findsNothing);
        expect(results.list, [null]);
      });
    }

    testWidgets('the confirm button is disabled while the sheet arrives', (
      tester,
    ) async {
      final results = await _pump(tester, _controller());
      await tester.tap(find.byKey(_openKey));
      await tester.pump(); // The sheet is built; the arm delay starts.
      // Mid-animation and until just before arming: taps do nothing.
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(spendConfirmKey), warnIfMissed: false);
      await tester.pump(
        spendConfirmArmDelay - const Duration(milliseconds: 200),
      );
      expect(
        tester.widget<FilledButton>(find.byKey(spendConfirmKey)).onPressed,
        isNull,
      );
      await tester.tap(find.byKey(spendConfirmKey), warnIfMissed: false);
      await tester.pump();
      expect(find.byKey(spendSheetKey), findsOneWidget);
      expect(results.list, isEmpty);
      await tester.pump(const Duration(milliseconds: 150));
      expect(
        tester.widget<FilledButton>(find.byKey(spendConfirmKey)).onPressed,
        isNotNull,
      );
      await tester.tap(find.byKey(spendConfirmKey));
      await tester.pumpAndSettle();
      expect(results.list.single, isNotNull);
    });

    testWidgets('a double tap on confirm makes one confirmation', (
      tester,
    ) async {
      final results = await _pump(tester, _controller());
      await _openArmed(tester);
      await tester.tap(find.byKey(spendConfirmKey));
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tap(find.byKey(spendConfirmKey), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(results.list, hasLength(1));
      expect(results.list.single, isNotNull);
    });

    testWidgets('a second request while a sheet is open gets nothing and '
        'opens no second sheet', (tester) async {
      final controller = _controller();
      final results = await _pump(tester, controller);
      await _openArmed(tester);
      expect(controller.isShowing, isTrue);
      // The "Get" button is behind the barrier; call the controller as a
      // second tap on it would.
      final second = await controller.confirm(
        tester.element(find.byKey(_openKey)),
        offer: _offer(),
        pluginName: 'Mock Store',
      );
      expect(second, isNull);
      await tester.pumpAndSettle();
      expect(find.byKey(spendSheetKey), findsOneWidget);
      await tester.tap(find.byKey(spendConfirmKey));
      await tester.pumpAndSettle();
      expect(results.list.single, isNotNull);
      expect(controller.isShowing, isFalse);
    });

    testWidgets('every confirmation is new: a fresh sheet, a new token', (
      tester,
    ) async {
      final results = await _pump(tester, _controller());
      for (var i = 0; i < 2; i++) {
        await _openArmed(tester);
        await tester.tap(find.byKey(spendConfirmKey));
        await tester.pumpAndSettle();
      }
      expect(results.list, hasLength(2));
      final [a!, b!] = results.list;
      expect(identical(a, b), isFalse);
      final ta = a.redeemForAcquire(pluginId: 'mock.store', bookId: 'B001');
      final tb = b.redeemForAcquire(pluginId: 'mock.store', bookId: 'B001');
      expect((ta as SpendRedeemed).token, isNot((tb as SpendRedeemed).token));
    });
  });

  group('contents', () {
    testWidgets('names the title, the plugin with its trust level, the cost '
        'and the balance', (tester) async {
      await _pump(tester, _controller());
      await _openArmed(tester);
      expect(find.text('Use 1 credit?'), findsOneWidget);
      expect(find.text('Dracula'), findsOneWidget);
      expect(find.text('From Mock Store · Unverified'), findsOneWidget);
      expect(find.text('Cost'), findsOneWidget);
      expect(find.text('1 credit'), findsOneWidget);
      expect(find.text('Your balance'), findsOneWidget);
      expect(find.text('3 credits'), findsOneWidget);
      expect(find.text('After this'), findsOneWidget);
      expect(find.text('2 credits'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Use 1 credit'), findsOneWidget);
    });

    testWidgets('without a balance or trust level it shows neither', (
      tester,
    ) async {
      await _pump(
        tester,
        _controller(),
        offer: _offer(credits: 5),
        trustLabel: null,
        creditBalance: null,
      );
      await _openArmed(tester);
      expect(find.text('Use 5 credits?'), findsOneWidget);
      expect(find.text('From Mock Store'), findsOneWidget);
      expect(find.text('Your balance'), findsNothing);
      expect(find.text('Use 5 credits'), findsOneWidget);
    });

    testWidgets('a cost above the balance is pointed out', (tester) async {
      await _pump(
        tester,
        _controller(),
        offer: _offer(credits: 4),
        creditBalance: 3,
      );
      await _openArmed(tester);
      expect(find.text('After this'), findsNothing);
      expect(find.textContaining('more than your balance'), findsOneWidget);
    });

    testWidgets('Cancel has focus when the sheet opens; nothing spends by '
        'default', (tester) async {
      final results = await _pump(tester, _controller());
      await _openArmed(tester);
      final cancel = tester.widget<OutlinedButton>(find.byKey(spendCancelKey));
      expect(cancel.autofocus, isTrue);
      expect(
        tester.widget<FilledButton>(find.byKey(spendConfirmKey)).autofocus,
        isFalse,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(results.list, [null]);
    });
  });

  group('accessibility', () {
    testWidgets('a screen reader hears the title, plugin and cost, and both '
        'buttons name the cost', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, _controller());
      await _openArmed(tester);
      final announcements = tester.takeAnnouncements();
      expect(announcements.map((a) => a.message), [
        'Use 1 credit for Dracula from Mock Store? Plugin: Unverified. '
            'Your balance: 3 credits.',
      ]);
      expect(
        tester.getSemantics(find.byKey(spendSummaryKey)),
        matchesSemantics(
          label:
              'Use 1 credit for Dracula from Mock Store? Plugin: '
              'Unverified. Your balance: 3 credits.',
        ),
      );
      expect(find.bySemanticsLabel('Use 1 credit for Dracula'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Cancel, do not use 1 credit'),
        findsOneWidget,
      );
      final header = find.semantics.byFlag(SemanticsFlag.isHeader);
      expect(header.evaluate().map((n) => n.label), contains('Use 1 credit?'));
      semantics.dispose();
    });

    testWidgets('the reading order is header, summary, Cancel, confirm', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, _controller());
      await _openArmed(tester);
      double top(Finder f) => tester.getRect(f).top;
      double left(Finder f) => tester.getRect(f).left;
      expect(
        top(find.text('Use 1 credit?')),
        lessThan(top(find.byKey(spendSummaryKey))),
      );
      expect(
        top(find.byKey(spendSummaryKey)),
        lessThan(top(find.byKey(spendCancelKey))),
      );
      expect(
        left(find.byKey(spendCancelKey)),
        lessThan(left(find.byKey(spendConfirmKey))),
      );
      semantics.dispose();
    });

    for (final (name, size) in [
      ('portrait', const Size(390, 844)),
      ('landscape', const Size(844, 390)),
      ('small portrait', const Size(320, 568)),
    ]) {
      for (final dark in [true, false]) {
        testWidgets('at 200% text in $name (${dark ? 'dark' : 'light'}) '
            'nothing overflows and the buttons stay 48 dp', (tester) async {
          await _pump(
            tester,
            _controller(),
            offer: _offer(
              credits: 12,
              title: 'The Strange Case of Dr Jekyll and Mr Hyde',
            ),
            textScale: 2,
            size: size,
            dark: dark,
          );
          await _openArmed(tester);
          expect(tester.takeException(), isNull);
          for (final key in [spendConfirmKey, spendCancelKey]) {
            final box = tester.getSize(find.byKey(key));
            expect(box.height, greaterThanOrEqualTo(48), reason: '$key');
            expect(box.width, greaterThanOrEqualTo(48), reason: '$key');
            final rect = tester.getRect(find.byKey(key));
            expect(rect.bottom, lessThanOrEqualTo(size.height));
            expect(rect.right, lessThanOrEqualTo(size.width));
          }
          await tester.tap(find.byKey(spendConfirmKey));
          await tester.pumpAndSettle();
          expect(find.byKey(spendSheetKey), findsNothing);
        });
      }
    }
  });
}
