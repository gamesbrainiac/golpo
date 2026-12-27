// "Preparing download" on the plugin book screen (task DBR-208 of
// add-librivox-debrid; downloads spec "Waiting while a source prepares a
// download"): Cancel, "This is taking longer than usual" with "Try again" and
// "Plugin settings", polite announcements once per state, 44 pt targets and
// no overflow at 200% text on a 320 pt phone. Waits run on the scenario
// clock. Regenerate the goldens from the `app/` directory with:
//   fvm flutter test --update-goldens test/features/book_detail/preparing_download_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/preparing_world.dart';
import '../../support/search_a11y_harness.dart';
import '../../theme/font_loader.dart';

const _themes = [('dark', true), ('light', false)];

List<String> _said() => [
  for (final s in searchA11y.said)
    if (!s.$1.endsWith(' result') && !s.$1.endsWith(' results')) s.$1,
];

Future<void> _open(WidgetTester tester, {bool dark = false}) async {
  tester.platformDispatcher.platformBrightnessTestValue = dark
      ? Brightness.dark
      : Brightness.light;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  useNarrowPhone(tester, height: 1100);
  await openFreeBookScreen(tester);
  useNarrowPhone(tester);
  await tester.pumpAndSettle();
}

/// No overflow, a label on every target, targets of 44 pt, no live region.
Future<void> _audit(WidgetTester tester, String name, bool dark) async {
  final handle = tester.ensureSemantics();
  try {
    await tester.pump();
    expect(tester.takeException(), isNull, reason: '$name overflows');
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    for (final node in tester.semantics.simulatedAccessibilityTraversal()) {
      expect(node.getSemanticsData().flagsCollection.isLiveRegion, isFalse);
    }
    await expectLater(
      find.byType(MaterialApp).first,
      matchesGoldenFile(
        'goldens/preparing_${name}_${dark ? 'dark' : 'light'}.png',
      ),
    );
  } finally {
    handle.dispose();
  }
}

void _keepFailing() {
  preparingWorld.descriptors.handler = (_) async => const StartDescriptorFailed(
    'rate-limited',
    retryAfterSeconds: 60,
    pluginHasAccount: false,
  );
  preparingWorld.elapseAfterTap = const Duration(minutes: 30);
}

void main() {
  setUpAll(loadGolpoFonts);

  for (final (theme, dark) in _themes) {
    group('at 200% text on 320 pt, $theme theme', () {
      testWidgets('preparing', tags: ['golden'], (tester) async {
        await _open(tester, dark: dark);
        await tapBookButton(tester, 'Download');
        expect(find.text('Preparing download'), findsOneWidget);
        expect(find.text('Cancel'), findsOneWidget);
        expect(find.text('Try again'), findsNothing);
        await _audit(tester, 'preparing', dark);
      });

      testWidgets(
        'preparing with the provider and progress',
        tags: ['golden'],
        (tester) async {
          answerPreparing(
            const PreparingDetail(provider: 'Premiumize', progress: 0.42),
          );
          await _open(tester, dark: dark);
          await tapBookButton(tester, 'Download');
          expect(find.text('Preparing download'), findsOneWidget);
          expect(
            find.text('Sent to Premiumize. Preparing: 42%'),
            findsOneWidget,
          );
          expect(find.text('Waiting less than a minute'), findsOneWidget);
          expect(find.text('Cancel'), findsOneWidget);
          await _audit(tester, 'preparing_provider', dark);
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
        },
      );

      testWidgets('taking longer', tags: ['golden'], (tester) async {
        final world = preparingWorld;
        _keepFailing();
        await _open(tester, dark: dark);
        await tapBookButton(tester, 'Download');
        expect(find.text('This is taking longer than usual'), findsOneWidget);
        expect(find.text('Try again'), findsOneWidget);
        expect(find.text('Plugin settings'), findsOneWidget);
        expect(find.text('Cancel'), findsNothing);
        await _audit(tester, 'taking_longer', dark);
        // "Try again" starts a fresh wait.
        final calls = world.descriptors.calls;
        await tester.tap(find.text('Try again'));
        await tester.pump();
        await tester.pump();
        expect(world.descriptors.calls, calls + 1);
        expect(find.text('Preparing download'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
      });
    });
  }

  group('the provider and its progress', () {
    LinearProgressIndicator bar(WidgetTester tester) =>
        tester.widget<LinearProgressIndicator>(
          find.byWidgetPredicate(
            (w) =>
                w is LinearProgressIndicator &&
                (w.key as ValueKey<String>?)?.value.startsWith(
                      'preparing-progress:',
                    ) ==
                    true,
          ),
        );

    testWidgets('the spoken label of the progress bar has no stray figure', (
      tester,
    ) async {
      answerPreparing(
        const PreparingDetail(provider: 'Premiumize', progress: 0),
      );
      await _open(tester);
      await tapBookButton(tester, 'Download');
      final handle = tester.ensureSemantics();
      try {
        await tester.pump();
        final spoken = [
          for (final node in tester.semantics.simulatedAccessibilityTraversal())
            if (node.getSemanticsData().label.contains('Sent to Premiumize'))
              node.getSemanticsData().label,
        ];
        expect(spoken, isNotEmpty);
        for (final label in spoken) {
          expect(label, startsWith('Sent to Premiumize. Preparing: 0%'));
        }
        // The bar itself says nothing: the line above it has the percent.
        for (final node in tester.semantics.simulatedAccessibilityTraversal()) {
          expect(node.getSemanticsData().value, isNot('0'));
        }
      } finally {
        handle.dispose();
      }
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });

    testWidgets('the detail follows each poll and the time waited', (
      tester,
    ) async {
      var progress = 0.42;
      preparingWorld.descriptors.handler = (_) async => StartDescriptorFailed(
        'rate-limited',
        retryAfterSeconds: 30,
        pluginHasAccount: false,
        preparing: PreparingDetail(provider: 'Premiumize', progress: progress),
      );
      await _open(tester);
      await tapBookButton(tester, 'Download');
      expect(find.text('Sent to Premiumize. Preparing: 42%'), findsOneWidget);
      expect(bar(tester).value, closeTo(0.42, 0.0001));
      progress = 0.6;
      await passTime(tester, const Duration(seconds: 90));
      expect(find.text('Sent to Premiumize. Preparing: 60%'), findsOneWidget);
      expect(bar(tester).value, closeTo(0.6, 0.0001));
      expect(find.text('Waiting 1 min'), findsOneWidget);
      // It is also an entry of the download queue, with the same detail.
      expect(preparingWorld.queue.queue, hasLength(1));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Download'), findsOneWidget);
      expect(preparingWorld.queue.queue, isEmpty);
    });

    testWidgets('stopped part way: after 5 minutes "Plugin settings" joins '
        'Cancel (task 7.9)', (tester) async {
      answerPreparing(
        const PreparingDetail(
          provider: 'TorBox',
          progress: 0.936085,
          stage: PreparingStage.queued,
        ),
      );
      await _open(tester);
      await tapBookButton(tester, 'Download');
      const line =
          'Sent to TorBox. Stopped at 93%: nobody is sharing the rest of the '
          'files right now.';
      expect(find.text(line), findsOneWidget);
      expect(find.text('Plugin settings'), findsNothing);
      final calls = preparingWorld.descriptors.calls;
      await passTime(tester, const Duration(minutes: 5, seconds: 20));
      expect(find.text(line), findsOneWidget);
      expect(
        find.textContaining('Nothing has changed for a while.'),
        findsOneWidget,
      );
      expect(find.text('Plugin settings'), findsOneWidget);
      expect(preparingWorld.descriptors.calls, calls + 10);
      // The Downloads entry keeps the same moment.
      expect(
        PreparingMetadata.decodeFigureSince(
          preparingWorld.queue.queue.single.metadataJson,
        ),
        isNotNull,
      );
      // It recovers: the percent moves again and the offer goes away.
      answerPreparing(
        const PreparingDetail(
          provider: 'TorBox',
          progress: 0.97,
          stage: PreparingStage.fetching,
        ),
      );
      await passTime(tester, const Duration(seconds: 31));
      expect(find.text('Sent to TorBox. Preparing: 97%'), findsOneWidget);
      expect(find.text(line), findsNothing);
      expect(
        find.textContaining('Nothing has changed for a while.'),
        findsNothing,
      );
      expect(find.text('Plugin settings'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Plugin settings'), findsNothing);
      expect(find.text('Download'), findsOneWidget);
    });

    testWidgets(
      'without a provider: the plugin\'s own sentence, an indeterminate bar',
      (tester) async {
        answerPreparing(null);
        await _open(tester);
        await tapBookButton(tester, 'Download');
        expect(
          find.text('LibriVox is preparing this download.'),
          findsOneWidget,
        );
        expect(bar(tester).value, isNull);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets('it follows the queue: Cancel in the Downloads tab', (
      tester,
    ) async {
      answerPreparing(const PreparingDetail(provider: 'TorBox'));
      await _open(tester);
      await tapBookButton(tester, 'Download');
      expect(
        find.text('Sent to TorBox. Waiting for it to prepare the files.'),
        findsOneWidget,
      );
      // The entry is removed from the queue (the tab's Cancel); the screen
      // offers Download again.
      final calls = preparingWorld.descriptors.calls;
      await preparingWorld.controller.cancel(
        preparingWorld.queue.queue.single.id,
      );
      await passTime(tester, const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('Download'), findsOneWidget);
      expect(find.text('Preparing download'), findsNothing);
      await passTime(
        tester,
        const Duration(minutes: 3),
        step: const Duration(seconds: 30),
      );
      expect(preparingWorld.descriptors.calls, calls);
    });
  });

  group('announcements', () {
    testWidgets('each state is said once, politely, never on a poll', (
      tester,
    ) async {
      preparingWorld.elapseAfterTap = Duration.zero;
      await _open(tester);
      await tapBookButton(tester, 'Download');
      await passTime(tester, const Duration(minutes: 3));
      expect(_said().where((s) => s == 'Preparing download'), hasLength(1));
      expect(
        searchA11y.said.where((s) => s.$1 == 'Preparing download').single.$2,
        isTrue,
        reason: 'polite',
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      // Preparing again after Download is news again.
      await tapBookButton(tester, 'Download');
      expect(_said().where((s) => s == 'Preparing download'), hasLength(2));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });

    testWidgets('"taking longer" is said once', (tester) async {
      _keepFailing();
      await _open(tester);
      await tapBookButton(tester, 'Download');
      await passTime(tester, const Duration(minutes: 5));
      expect(
        _said().where((s) => s == 'This is taking longer than usual'),
        hasLength(1),
      );
    });
  });
}
