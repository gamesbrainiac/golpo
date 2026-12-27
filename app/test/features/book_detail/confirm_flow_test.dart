// The host confirmation sheet on the book detail screen (task SRD-210 of
// add-search-and-downloads; spec "Host-owned confirmation before spending",
// "Confirmation cannot be skipped", "Single-use confirmation token"; design
// D6): every credit spend shows the sheet, nothing is sent before Confirm,
// one Confirm spends once, and no setting or one-tap mode exists.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';
import 'package:golpo/features/book_detail/plugin_book_providers.dart';
import 'package:golpo/features/book_detail/plugin_book_spend.dart';
import 'package:golpo/features/plugins/confirm/spend_confirmation_sheet.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/book_detail_harness.dart';
import '../../support/plugin_ui_harness.dart';
import '../../support/search_a11y_harness.dart';
import '../../theme/font_loader.dart';

const _question = 'Use 1 credit for Dracula from Mock Store?';

/// Records the hand-off to the download task.
final class _Actions extends HostPluginBookActions {
  final downloads = <PluginBookActionTarget>[];

  @override
  Future<void> startDownload(
    BuildContext context,
    PluginBookActionTarget t,
  ) async => downloads.add(t);
}

Future<_Actions> _open(
  WidgetTester tester, {
  int balance = 5,
  int cost = 1,
  bool productionActions = false,
}) async {
  final actions = _Actions();
  bookScenario
    ..details = draculaDetails(availability: CreditAvailability(cost))
    ..account = AcquisitionAccount.signedIn(balance: balance);
  if (!productionActions) {
    bookScenario.extraOverrides.add(
      pluginBookActionsProvider.overrideWithValue(actions),
    );
  }
  await openBookFromSearch(tester);
  return actions;
}

/// Scripts the plugin's answers; [acquire] may be a future to hold the call.
ScriptedBookPorts _script({
  required FutureOr<AcquireAnswer> acquire,
  EntitlementAnswer? entitlement,
}) {
  final ports = bookScenario.ports;
  ports.acquire.handler = (_) async => acquire;
  if (entitlement != null) {
    ports.entitlement.handler = (_) async => entitlement;
  }
  return ports;
}

Future<void> _tapUse(WidgetTester tester) async {
  await tester.tap(find.byKey(pluginBookPrimaryKey));
  await tester.pumpAndSettle();
}

/// Waits until Confirm is armed.
Future<void> _arm(WidgetTester tester) async {
  await tester.pump(spendConfirmArmDelay);
  await tester.pumpAndSettle();
}

Future<void> _confirm(WidgetTester tester) async {
  await _arm(tester);
  await tester.tap(find.byKey(spendConfirmKey));
  await tester.pumpAndSettle();
}

void main() {
  group('the plugin or its account changes', () {
    void raise(PluginGenerationCause cause) => bookScenario.ports.generations
        .raise(pluginScenario.plugin('Mock Store').id, cause);

    for (final (cause, reason) in [
      (PluginGenerationCause.updated, 'Mock Store was updated'),
      (
        PluginGenerationCause.account,
        'your Mock Store account may have changed',
      ),
      (
        PluginGenerationCause.availability,
        'Mock Store was turned off or reinstalled',
      ),
    ]) {
      testWidgets('with the sheet open (${cause.name}): it closes with the '
          'reason, reads again, and only a new Confirm spends, at 200% text '
          'on 320 pt', (tester) async {
        await tester.runAsync(ensureGolpoFonts);
        useNarrowPhone(tester);
        recordAnnouncements(tester);
        await _open(tester);
        _script(
          acquire: const AcquireAccepted(pending: false),
          entitlement: const EntitlementVerified(),
        );
        await tester.ensureVisible(find.byKey(pluginBookPrimaryKey));
        await _tapUse(tester);
        await _arm(tester);
        final reads = bookScenario.detailsCalls;
        bookScenario
          ..details = draculaDetails(availability: const CreditAvailability(2))
          ..account = const AcquisitionAccount.signedIn(balance: 9);

        raise(cause);
        await tester.pumpAndSettle();
        final sentence = 'Nothing was spent: $reason. Confirm again.';
        expect(find.byKey(spendSheetKey), findsNothing);
        expect(find.text(sentence), findsOneWidget);
        expect(searchA11y.said.where((s) => s == (sentence, true)), [
          (sentence, true),
        ]);
        expect(bookScenario.detailsCalls, reads + 1);
        // The whole sentence is on the screen, above the pinned button.
        final shown = tester.getRect(find.text(sentence));
        expect(shown.top, greaterThanOrEqualTo(0));
        expect(
          shown.bottom,
          lessThanOrEqualTo(
            tester.getRect(find.byKey(pluginBookPrimaryKey)).top,
          ),
        );
        expect(find.text('9 credits', skipOffstage: false), findsOneWidget);
        expect(bookScenario.ports.acquire.calls, isEmpty);
        expect(tester.takeException(), isNull);

        await tester.ensureVisible(find.byKey(pluginBookPrimaryKey));
        await _tapUse(tester);
        expect(
          find.text('Use 2 credits for Dracula from Mock Store?'),
          findsOneWidget,
        );
        await _confirm(tester);
        expect(bookScenario.ports.acquire.calls.single.credits, 2);
      });
    }

    testWidgets('while the details are read again the sentence shows and '
        'nothing can be tapped', (tester) async {
      await _open(tester);
      await _tapUse(tester);
      bookScenario.holdDetails();
      raise(PluginGenerationCause.updated);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(find.byKey(spendSheetKey), findsNothing);
      expect(
        find.textContaining('Nothing was spent: Mock Store was updated'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(pluginBookPrimaryKey));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(spendSheetKey), findsNothing);
      bookScenario.releaseDetails();
      await tester.pumpAndSettle();
      expect(bookScenario.ports.acquire.calls, isEmpty);
    });
  });

  group('the sheet', () {
    testWidgets('names the title, plugin, cost and balance; Confirm and '
        'Cancel are 44 pt and say the cost', (tester) async {
      final semantics = tester.ensureSemantics();
      await _open(tester);
      await _tapUse(tester);
      expect(find.byKey(spendSheetKey), findsOneWidget);
      expect(find.text(_question), findsOneWidget);
      expect(
        find.text('Your balance: 5 credits. After this: 4 credits.'),
        findsOneWidget,
      );
      expect(find.text('Confirm'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      for (final (key, label) in [
        (spendConfirmKey, 'Confirm, use 1 credit'),
        (spendCancelKey, 'Cancel, do not use 1 credit'),
      ]) {
        final size = tester.getSize(find.byKey(key));
        expect(size.width, greaterThanOrEqualTo(44));
        expect(size.height, greaterThanOrEqualTo(44));
        expect(tester.getSemantics(find.byKey(key)).label, label);
      }
      expect(bookScenario.ports.acquire.calls, isEmpty);
      semantics.dispose();
    });

    for (final (trust, badge) in [
      (PluginTrust.unverified, 'Unverified'),
      (PluginTrust.firstParty, 'Golpo'),
    ]) {
      testWidgets('shows the host trust badge "$badge" of the installed '
          'plugin', (tester) async {
        pluginScenario.plugin('Mock Store').trust = trust;
        // The production actions: the trust comes from the installed plugin.
        await _open(tester, productionActions: true);
        await _tapUse(tester);
        expect(
          find.descendant(
            of: find.byKey(spendSheetKey),
            matching: find.text(badge),
          ),
          findsOneWidget,
        );
      });
    }

    testWidgets('plugin text is plain text, never markup', (tester) async {
      bookScenario.details = draculaDetails(title: '<b>Dracula</b>');
      await openBookFromSearch(tester);
      await _tapUse(tester);
      expect(
        find.text('Use 1 credit for <b>Dracula</b> from Mock Store?'),
        findsOneWidget,
      );
    });

    testWidgets('Confirm stays off until the sheet has settled', (
      tester,
    ) async {
      await _open(tester);
      await tester.tap(find.byKey(pluginBookPrimaryKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester.widget<FilledButton>(find.byKey(spendConfirmKey)).onPressed,
        isNull,
      );
      await tester.tap(find.byKey(spendConfirmKey), warnIfMissed: false);
      await tester.pump();
      expect(bookScenario.ports.acquire.calls, isEmpty);
      await tester.pumpAndSettle();
    });
  });

  group('cancel spends nothing', () {
    Future<void> expectCancelled(WidgetTester tester) async {
      expect(find.byKey(spendSheetKey), findsNothing);
      expect(bookScenario.ports.acquire.calls, isEmpty);
      final rows = await bookScenario.audit.list();
      expect(rows.map((r) => r.outcome), [AcquisitionOutcome.cancelled]);
      expect(rows.single.confirmationKind, 'sheet');
      expect(find.byKey(pluginBookPrimaryKey), findsOneWidget);
    }

    testWidgets('Cancel', (tester) async {
      await _open(tester);
      await _tapUse(tester);
      await tester.tap(find.byKey(spendCancelKey));
      await tester.pumpAndSettle();
      await expectCancelled(tester);
    });

    testWidgets('a barrier tap', (tester) async {
      await _open(tester);
      await _tapUse(tester);
      await tester.tapAt(const Offset(195, 20));
      await tester.pumpAndSettle();
      await expectCancelled(tester);
    });

    testWidgets('back', (tester) async {
      await _open(tester);
      await _tapUse(tester);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      await expectCancelled(tester);
    });

    testWidgets('a swipe down', (tester) async {
      await _open(tester);
      await _tapUse(tester);
      await tester.fling(find.byKey(spendSheetKey), const Offset(0, 600), 2000);
      await tester.pumpAndSettle();
      await expectCancelled(tester);
    });

    testWidgets('the app going to the background', (tester) async {
      await _open(tester);
      await _tapUse(tester);
      await _arm(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      await expectCancelled(tester);
    });
  });

  group('confirm', () {
    testWidgets('one Confirm: one acquire with a fresh token, then the '
        'download hand-off', (tester) async {
      final actions = await _open(tester);
      final ports = _script(
        acquire: const AcquireAccepted(pending: false),
        entitlement: const EntitlementVerified(),
      );
      await _tapUse(tester);
      expect(ports.acquire.calls, isEmpty);
      await _confirm(tester);
      expect(ports.acquire.calls, hasLength(1));
      final call = ports.acquire.calls.single;
      expect(call.credits, 1);
      expect(call.title.sourceId, 'mock-store-0');
      expect(call.token, isNotEmpty);
      expect(actions.downloads, hasLength(1));
      final rows = await bookScenario.audit.list();
      expect(rows.single.outcome, AcquisitionOutcome.completed);
      expect(rows.single.confirmationKind, 'sheet');
    });

    testWidgets('a double tap on Confirm spends once', (tester) async {
      await _open(tester);
      final ports = _script(
        acquire: const AcquireAccepted(pending: false),
        entitlement: const EntitlementVerified(),
      );
      await _tapUse(tester);
      await _arm(tester);
      await tester.tap(find.byKey(spendConfirmKey));
      await tester.pump(const Duration(milliseconds: 30));
      await tester.tap(find.byKey(spendConfirmKey), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(ports.acquire.calls, hasLength(1));
      expect((await bookScenario.audit.list()), hasLength(1));
    });

    testWidgets('an approval older than its window is refused: the sheet '
        'asks again with the refreshed facts', (tester) async {
      await _open(tester);
      final ports = _script(
        acquire: const AcquireAccepted(pending: false),
        entitlement: const EntitlementVerified(),
      );
      await _tapUse(tester);
      await _arm(tester);
      // The sheet stays open past the freshness window.
      bookScenario.clock.advance(const Duration(seconds: 61));
      await tester.tap(find.byKey(spendConfirmKey));
      await tester.pumpAndSettle();
      expect(ports.acquire.calls, isEmpty);
      expect(find.byKey(spendSheetKey), findsOneWidget);
      await _confirm(tester);
      expect(ports.acquire.calls, hasLength(1));
    });

    testWidgets('a changed cost shows "Cost changed" and needs a new Confirm', (
      tester,
    ) async {
      await _open(tester);
      final ports = bookScenario.ports;
      bookScenario.clock.advance(const Duration(seconds: 61));
      bookScenario.details = draculaDetails(
        availability: const CreditAvailability(2),
      );
      await _tapUse(tester);
      expect(find.text('Cost changed'), findsOneWidget);
      expect(
        find.text('Use 2 credits for Dracula from Mock Store?'),
        findsOneWidget,
      );
      expect(ports.acquire.calls, isEmpty);
    });
  });

  group('failures never retry a spend by themselves', () {
    testWidgets('no answer: uncertain, one call, and Try again asks again', (
      tester,
    ) async {
      await _open(tester);
      final ports = _script(
        acquire: const AcquireNoAnswer('network'),
        entitlement: const EntitlementUnknown('network'),
      );
      await _tapUse(tester);
      await _confirm(tester);
      expect(find.textContaining('could not confirm whether'), findsWidgets);
      await tester.pump(const Duration(minutes: 3));
      expect(ports.acquire.calls, hasLength(1));
      final rows = await bookScenario.audit.list();
      expect(rows.single.outcome, AcquisitionOutcome.unknown);
      // Try again: the details show again; a tap opens a NEW confirmation.
      await tester.tap(find.byKey(pluginBookRetryKey));
      await tester.pumpAndSettle();
      expect(ports.acquire.calls, hasLength(1));
      expect(find.byKey(spendSheetKey), findsOneWidget);
      expect(
        find.textContaining('You may already have been charged'),
        findsOneWidget,
      );
      await _confirm(tester);
      expect(ports.acquire.calls, hasLength(2));
      expect(ports.acquire.calls[0].token, isNot(ports.acquire.calls[1].token));
    });

    testWidgets('a clean refusal shows its message and spends nothing more', (
      tester,
    ) async {
      await _open(tester);
      final ports = _script(acquire: const AcquireRejected('not-entitled'));
      await _tapUse(tester);
      await _confirm(tester);
      expect(ports.acquire.calls, hasLength(1));
      await tester.pump(const Duration(minutes: 3));
      expect(ports.acquire.calls, hasLength(1));
    });
  });

  testWidgets('leaving the screen while the spend is in flight neither '
      'cancels it nor throws', (tester) async {
    await _open(tester);
    final gate = Completer<AcquireAnswer>();
    final ports = _script(
      acquire: gate.future,
      entitlement: const EntitlementVerified(),
    );
    await _tapUse(tester);
    await _confirm(tester);
    expect(ports.acquire.calls, hasLength(1));
    await tester.tap(find.byKey(pluginBookBackKey));
    await tester.pumpAndSettle();
    gate.complete(const AcquireAccepted(pending: false));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(ports.acquire.calls, hasLength(1));
    final rows = await bookScenario.audit.list();
    expect(rows, hasLength(1));
    expect(rows.single.outcome, isNot(AcquisitionOutcome.cancelled));
  });

  group('there is no way to skip the confirmation', () {
    testWidgets('every spend, however many, shows the sheet first', (
      tester,
    ) async {
      await _open(tester);
      final ports = _script(
        acquire: const AcquireNoAnswer('network'),
        entitlement: const EntitlementUnknown('network'),
      );
      for (var i = 1; i <= 3; i++) {
        // The first spend starts at the credit action, the next ones at
        // "Try again": both end in the sheet, never in an acquire call.
        await tester.tap(
          find.byKey(i == 1 ? pluginBookPrimaryKey : pluginBookRetryKey),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(spendSheetKey), findsOneWidget, reason: 'spend $i');
        expect(ports.acquire.calls, hasLength(i - 1));
        await _confirm(tester);
        expect(ports.acquire.calls, hasLength(i));
      }
    });

    test('the app stores no setting that could skip it', () {
      // Every settings-store key the shipped source declares (the app's and
      // the packages').
      final keys = <String>{};
      final declared = RegExp(
        r'''(?:\w*SettingKey|static const key)\s*=\s*['"]([^'"]+)['"]''',
      );
      for (final f in [
        ..._appSources(),
        ...Directory('../packages')
            .listSync()
            .whereType<Directory>()
            .map((d) => Directory('${d.path}/lib'))
            .where((d) => d.existsSync())
            .expand((d) => d.listSync(recursive: true).whereType<File>())
            .where((f) => f.path.endsWith('.dart')),
      ]) {
        keys.addAll(
          declared.allMatches(f.readAsStringSync()).map((m) => m.group(1)!),
        );
      }
      expect(keys, containsAll(['theme_mode', 'library.sort']));
      final skip = RegExp(
        r'confirm|spend|skip|one.?tap|credit|purchase|ask|acquire',
        caseSensitive: false,
      );
      expect(keys.where(skip.hasMatch), isEmpty, reason: '$keys');
    });

    test('the sheet is the only way a spend is confirmed', () {
      final sources = {
        for (final f in _appSources())
          f.path: _stripComments(f.readAsStringSync()),
      };
      Iterable<String> using(String pattern, {Set<String> except = const {}}) =>
          sources.entries
              .where(
                (e) =>
                    RegExp(pattern).hasMatch(e.value) &&
                    !except.any(e.key.endsWith),
              )
              .map((e) => e.key);
      // The old confirm-and-mint path is gone: nothing in the app mints a
      // confirmation except from a redeemed core approval.
      expect(
        using(
          r'\bissueAfterUserConfirmed\b|\bSpendOffer\b|'
          r'SpendConfirmationController',
        ),
        isEmpty,
      );
      // Only the spend flow asks the controller for an approval or acquires.
      expect(using(r'\.confirm\(\s*\)'), _only('plugin_book_spend.dart'));
      expect(using(r'\.acquire\(\s*approval'), _only('plugin_book_spend.dart'));
      // Only that flow opens the sheet.
      expect(
        using(
          r'showSpendConfirmationSheet\(',
          except: {'spend_confirmation_sheet.dart'},
        ),
        _only('plugin_book_spend.dart'),
      );
    });
  });
}

Iterable<File> _appSources() =>
    Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));

String _stripComments(String s) =>
    s.replaceAll(RegExp(r'//.*$', multiLine: true), '');

Matcher _only(String file) => predicate<Iterable<String>>(
  (l) => l.length == 1 && l.single.endsWith(file),
  'only $file',
);
