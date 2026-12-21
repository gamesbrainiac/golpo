// The host spend confirmation sheet (task SRD-210; spec "Host-owned
// confirmation before spending", "Sheet is accessible"; design D6): it
// reports only the user's choice, true from Confirm and nothing else, and
// shows what the core's ConfirmationSheet says.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/confirm/spend_confirmation_sheet.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

const _openKey = ValueKey('open-sheet');

ConfirmationSheet _sheet({
  int credits = 1,
  int balance = 3,
  String title = 'Dracula',
  int? previous,
  String? warning,
}) => ConfirmationSheet(
  title: title,
  pluginName: 'Mock Store',
  credits: credits,
  balanceBefore: balance,
  previousCredits: previous,
  warning: warning,
);

/// Pumps a screen whose button shows the sheet; each result is appended.
Future<List<bool>> _pump(
  WidgetTester tester, {
  ConfirmationSheet? sheet,
  PluginTrust trust = PluginTrust.unverified,
  Stream<AcquisitionState>? states,
  double textScale = 1,
  Size size = const Size(390, 844),
  bool dark = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final results = <bool>[];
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
              onPressed: () async => results.add(
                await showSpendConfirmationSheet(
                  context,
                  sheet: sheet ?? _sheet(),
                  trust: trust,
                  states: states,
                ),
              ),
              child: const Text('Get'),
            ),
          ),
        ),
      ),
    ),
  );
  return results;
}

Future<void> _openArmed(WidgetTester tester) async {
  await tester.tap(find.byKey(_openKey));
  await tester.pumpAndSettle();
  expect(find.byKey(spendSheetKey), findsOneWidget);
  await tester.pump(spendConfirmArmDelay);
  await tester.pumpAndSettle();
}

void main() {
  group('only the Confirm button says yes', () {
    testWidgets('Confirm returns true once', (tester) async {
      final results = await _pump(tester);
      await _openArmed(tester);
      await tester.tap(find.byKey(spendConfirmKey));
      await tester.pumpAndSettle();
      expect(find.byKey(spendSheetKey), findsNothing);
      expect(results, [true]);
    });

    testWidgets('Cancel returns false', (tester) async {
      final results = await _pump(tester);
      await _openArmed(tester);
      await tester.tap(find.byKey(spendCancelKey));
      await tester.pumpAndSettle();
      expect(results, [false]);
    });

    testWidgets('a barrier tap returns false', (tester) async {
      final results = await _pump(tester);
      await _openArmed(tester);
      await tester.tapAt(const Offset(195, 20));
      await tester.pumpAndSettle();
      expect(results, [false]);
    });

    testWidgets('back returns false', (tester) async {
      final results = await _pump(tester);
      await _openArmed(tester);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(results, [false]);
    });

    testWidgets('a swipe down returns false', (tester) async {
      final results = await _pump(tester);
      await _openArmed(tester);
      await tester.fling(find.byKey(spendSheetKey), const Offset(0, 600), 2000);
      await tester.pumpAndSettle();
      expect(results, [false]);
    });

    testWidgets('Enter on the focused Cancel does not spend', (tester) async {
      final results = await _pump(tester);
      await _openArmed(tester);
      expect(
        tester.widget<OutlinedButton>(find.byKey(spendCancelKey)).autofocus,
        isTrue,
      );
      expect(
        tester.widget<FilledButton>(find.byKey(spendConfirmKey)).autofocus,
        isFalse,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(results, [false]);
    });

    testWidgets('it closes, spending nothing, when the controller leaves the '
        'confirming state', (tester) async {
      final states = _Feed();
      addTearDown(states.close);
      final results = await _pump(tester, states: states.stream);
      await _openArmed(tester);
      states.add(const AcquisitionLoading());
      await tester.pumpAndSettle();
      expect(find.byKey(spendSheetKey), findsNothing);
      expect(results, [false]);
    });

    testWidgets('the app going to the background closes it', (tester) async {
      final results = await _pump(tester);
      await _openArmed(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump();
      expect(results, [false]);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byKey(spendSheetKey), findsNothing);
    });

    testWidgets('Confirm is disabled while the sheet arrives', (tester) async {
      final results = await _pump(tester);
      await tester.tap(find.byKey(_openKey));
      await tester.pump();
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
      expect(results, isEmpty);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(spendConfirmKey));
      await tester.pumpAndSettle();
      expect(results, [true]);
    });

    testWidgets('a double tap on Confirm answers once', (tester) async {
      final results = await _pump(tester);
      await _openArmed(tester);
      await tester.tap(find.byKey(spendConfirmKey));
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tap(find.byKey(spendConfirmKey), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(results, [true]);
    });
  });

  group('contents', () {
    testWidgets('the question, the balance before and after, Confirm and '
        'Cancel; no remember-my-choice control', (tester) async {
      await _pump(tester);
      await _openArmed(tester);
      expect(
        find.text('Use 1 credit for Dracula from Mock Store?'),
        findsOneWidget,
      );
      expect(
        find.text('Your balance: 3 credits. After this: 2 credits.'),
        findsOneWidget,
      );
      expect(find.text('Confirm'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);
      expect(find.byType(Switch), findsNothing);
      expect(find.textContaining('remember', findRichText: true), findsNothing);
    });

    for (final (trust, badge) in [
      (PluginTrust.unverified, 'Unverified'),
      (PluginTrust.firstParty, 'Golpo'),
    ]) {
      testWidgets('shows the host trust badge "$badge" and reads it', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await _pump(tester, trust: trust);
        await _openArmed(tester);
        expect(
          find.descendant(
            of: find.byKey(spendSheetKey),
            matching: find.text(badge),
          ),
          findsOneWidget,
        );
        expect(
          tester.getSemantics(find.byKey(spendSummaryKey)).label,
          contains('Plugin: $badge.'),
        );
        expect(
          tester.getRect(find.text(badge)).top,
          lessThan(tester.getRect(find.byKey(spendCancelKey)).top),
        );
        semantics.dispose();
      });
    }

    testWidgets('a changed cost says so; an earlier uncertain spend warns', (
      tester,
    ) async {
      await _pump(
        tester,
        sheet: _sheet(
          credits: 2,
          previous: 1,
          warning: ConfirmationStrings.duplicateRisk,
        ),
      );
      await _openArmed(tester);
      expect(find.text('Cost changed'), findsOneWidget);
      expect(find.text(ConfirmationStrings.duplicateRisk), findsOneWidget);
      expect(
        find.text('Use 2 credits for Dracula from Mock Store?'),
        findsOneWidget,
      );
    });
  });

  group('accessibility', () {
    testWidgets('a screen reader hears title, plugin and cost; both buttons '
        'name the cost', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester);
      await _openArmed(tester);
      const spoken =
          'Use 1 credit for Dracula from Mock Store? Plugin: Unverified. '
          'Your balance: 3 credits. After this: 2 credits.';
      expect(tester.takeAnnouncements().map((a) => a.message), [spoken]);
      expect(
        tester.getSemantics(find.byKey(spendSummaryKey)),
        matchesSemantics(label: spoken),
      );
      expect(find.bySemanticsLabel('Confirm, use 1 credit'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Cancel, do not use 1 credit'),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('reading order: summary, Cancel, then Confirm', (tester) async {
      await _pump(tester);
      await _openArmed(tester);
      expect(
        tester.getRect(find.byKey(spendSummaryKey)).top,
        lessThan(tester.getRect(find.byKey(spendCancelKey)).top),
      );
      expect(
        tester.getRect(find.byKey(spendCancelKey)).left,
        lessThan(tester.getRect(find.byKey(spendConfirmKey)).left),
      );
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
            sheet: _sheet(
              credits: 12,
              balance: 20,
              title: 'The Strange Case of Dr Jekyll and Mr Hyde',
              previous: 11,
              warning: ConfirmationStrings.duplicateRisk,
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

/// A stream the test feeds by hand.
final class _Feed {
  final _c = StreamController<AcquisitionState>.broadcast();
  Stream<AcquisitionState> get stream => _c.stream;
  void add(AcquisitionState s) => _c.add(s);
  Future<void> close() => _c.close();
}
