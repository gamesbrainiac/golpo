// The Downloads tab (task 3.19 of add-search-and-downloads): sections,
// rows, controls, throttled progress, the time-left estimate, the empty
// state, announcements, 200% text on a 320 pt phone with 44 pt targets, and
// goldens in the dark and the light theme. Regenerate the goldens from the
// `app/` directory with:
//   fvm flutter test --update-goldens test/features/downloads/downloads_screen_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_policy.dart';
import 'package:golpo/features/downloads/downloads_providers.dart';
import 'package:golpo/features/downloads/downloads_row.dart';
import 'package:golpo/features/downloads/downloads_screen.dart';
import 'package:golpo/features/search/search_screen.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/downloads_harness.dart';
import '../../support/search_a11y_harness.dart';
import '../../theme/font_loader.dart';

const _themes = [('dark', true), ('light', false)];

/// Lets a pushed queue reach the screen (the stream, then the rebuild).
Future<void> twice(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

void main() {
  setUpAll(loadGolpoFonts);

  const paused = DownloadEntryState.paused;
  const waiting = DownloadEntryState.waiting;
  const queued = DownloadEntryState.queued;
  const attention = DownloadEntryState.needsAttention;
  const finished = DownloadEntryState.finished;

  Future<void> open(WidgetTester tester, {bool dark = false}) async {
    tester.platformDispatcher.platformBrightnessTestValue = dark
        ? Brightness.dark
        : Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await openDownloadsTab(tester);
  }

  void seed(List<DownloadItemSpec> specs) {
    final s = downloadsScenario;
    s.controller.set([for (final spec in specs) spec(s)]);
  }

  group('sections', () {
    testWidgets('are in order with their headings and empty ones hidden', (
      tester,
    ) async {
      seed([
        (s) => s.item('Walden', state: finished),
        (s) =>
            s.item('Persuasion', state: attention, errorCode: 'verify-failed'),
        (s) => s.item('Moby Dick', state: waiting, reason: 'waiting-wifi'),
        (s) => s.item('Dracula', percent: 42),
      ]);
      await open(tester);
      final ys = [
        for (final h in ['Active', 'Waiting', 'Needs attention', 'Finished'])
          tester.getTopLeft(find.byKey(downloadSectionKey(h))).dy,
      ];
      expect(ys, orderedEquals([...ys]..sort()));
      expect(ys.toSet(), hasLength(4));

      seed([(s) => s.item('Dracula', percent: 42)]);
      await twice(tester);
      expect(find.byKey(downloadSectionKey('Active')), findsOneWidget);
      for (final h in ['Waiting', 'Needs attention', 'Finished']) {
        expect(find.byKey(downloadSectionKey(h)), findsNothing);
      }
    });

    testWidgets('headings are semantics headers', (tester) async {
      final handle = tester.ensureSemantics();
      seed([(s) => s.item('Dracula', percent: 42)]);
      await open(tester);
      expect(
        tester.getSemantics(find.text('Active')),
        matchesSemantics(label: 'Active', isHeader: true),
      );
      handle.dispose();
    });

    testWidgets('a paused entry is listed with Active and offers Resume', (
      tester,
    ) async {
      seed([(s) => s.item('Dracula', state: paused, percent: 40)]);
      await open(tester);
      expect(find.byKey(downloadSectionKey('Active')), findsOneWidget);
      expect(find.text('Paused'), findsOneWidget);
      expect(find.text('40%'), findsOneWidget);
      expect(find.text('Resume'), findsOneWidget);
      expect(find.text('Pause'), findsNothing);
    });
  });

  group('active rows and the time left', () {
    testWidgets('a steady rate shows bytes and minutes left', (tester) async {
      final s = downloadsScenario;
      final base = s.item('Dracula', percent: 42);
      await open(tester);
      await s.stream(tester, base, seconds: 20, bytesPerSecond: 241667);
      expect(find.byKey(downloadProgressKey(base.id)), findsOneWidget);
      expect(find.text('42%'), findsOneWidget);
      expect(find.text('126 MB of 300 MB'), findsOneWidget);
      expect(find.text('12 min left'), findsOneWidget);
    });

    testWidgets('says Calculating before 10 seconds are measured', (
      tester,
    ) async {
      final s = downloadsScenario;
      final base = s.item('Dracula', percent: 42);
      await open(tester);
      await s.stream(tester, base, seconds: 9, bytesPerSecond: 241667);
      expect(find.text('Calculating'), findsOneWidget);
      expect(find.textContaining('left'), findsNothing);
    });

    testWidgets('says Calculating when the rate is unusable', (tester) async {
      final s = downloadsScenario;
      final base = s.item('Dracula', percent: 42);
      await open(tester);
      await s.stream(tester, base, seconds: 30, bytesPerSecond: 0);
      expect(find.text('Calculating'), findsOneWidget);
    });

    testWidgets('a pause starts the measurement again', (tester) async {
      final s = downloadsScenario;
      final base = s.item('Dracula', percent: 42);
      await open(tester);
      await s.stream(tester, base, seconds: 20, bytesPerSecond: 241667);
      expect(find.text('12 min left'), findsOneWidget);
      s.controller.set([s.moved(base, base.bytesDone)]);
      s.controller.set([s.inState(base, paused)]);
      await twice(tester);
      expect(find.text('Calculating'), findsNothing);
      expect(find.text('Paused'), findsOneWidget);
    });

    testWidgets('reads as one sentence with a value', (tester) async {
      final handle = tester.ensureSemantics();
      final s = downloadsScenario;
      final base = s.item('Dracula', percent: 42);
      await open(tester);
      await s.stream(tester, base, seconds: 20, bytesPerSecond: 241667);
      final node = tester.getSemantics(find.byKey(downloadRowKey(base.id)));
      expect(
        _spoken(node),
        contains('Dracula, downloading, 42 percent, 12 minutes left'),
      );
      handle.dispose();
    });
  });

  group('throttling', () {
    testWidgets('shows progress at most twice per second', (tester) async {
      final s = downloadsScenario;
      final base = s.item('Dracula', percent: 10);
      await open(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DownloadsScreen)),
      );
      var emitted = 0;
      final sub = container.listen(downloadRowsProvider, (_, _) => emitted++);
      addTearDown(sub.close);
      // Bytes arrive every 50 ms for 5 seconds.
      for (var i = 1; i <= 100; i++) {
        s.clock.advance(const Duration(milliseconds: 50));
        s.controller.set([s.moved(base, base.bytesDone + i * 100000)]);
        await tester.pump();
      }
      await twice(tester);
      // At most 2 per second (plus the one that opened the window).
      expect(emitted, lessThanOrEqualTo(2 * 5 + 1));
      expect(emitted, greaterThan(1));
      // The last value is never lost: the trailing update shows it.
      s.clock.advance(DownloadsPolicy.progressInterval);
      await twice(tester);
      expect(
        container.read(downloadRowsProvider).requireValue.single.item.bytesDone,
        base.bytesDone + 100 * 100000,
      );
    });

    testWidgets('a state change is shown at once', (tester) async {
      final s = downloadsScenario;
      final base = s.item('Dracula', percent: 10);
      seed([(_) => base]);
      await open(tester);
      s.controller.set([s.item('Dracula', state: paused, percent: 10)]);
      await twice(tester);
      expect(find.text('Paused'), findsOneWidget);
    });
  });

  group('waiting rows', () {
    testWidgets('waiting for Wi-Fi offers Download now on cellular', (
      tester,
    ) async {
      seed([
        (s) => s.item('Moby Dick', state: waiting, reason: 'waiting-wifi'),
      ]);
      await open(tester);
      expect(find.text('Waiting for Wi-Fi'), findsWidgets);
      await tester.tap(find.text('Download now on cellular'));
      await twice(tester);
      expect(downloadsScenario.controller.calls, [
        'cellular:${downloadsScenario.controller.current.single.id}',
      ]);
    });

    testWidgets('network, storage and queue reasons are plain words', (
      tester,
    ) async {
      seed([
        (s) => s.item('A', state: waiting, reason: 'waiting-network'),
        (s) => s.item('B', state: waiting, reason: 'low-storage'),
        (s) => s.item('C', state: queued),
        (s) => s.item('D', state: waiting, reason: 'something-new'),
      ]);
      await open(tester);
      expect(find.text('Waiting for network'), findsOneWidget);
      expect(find.text('Not enough storage'), findsOneWidget);
      expect(find.text('Waiting in line'), findsNWidgets(2));
      expect(find.text('Download now on cellular'), findsNothing);
      expect(find.textContaining('something-new'), findsNothing);
    });
  });

  group('needs attention rows', () {
    testWidgets('each known code has its own sentence and Retry', (
      tester,
    ) async {
      const codes = [
        'verify-failed',
        'verify-io-error',
        'decrypt-failed',
        'decrypt-io-error',
        'server-error',
        'not-found',
      ];
      useDevice(tester, phone, size: const Size(400, 3000));
      seed([
        for (final c in codes)
          (s) => s.item(c, state: attention, errorCode: c, fix: 'retry'),
      ]);
      await open(tester);
      final sentences = {
        for (final w in tester.widgetList<Text>(find.byType(Text)))
          if (w.data != null && w.data!.endsWith('.')) w.data!,
      };
      expect(sentences, hasLength(codes.length));
      expect(find.text('Retry'), findsNWidgets(codes.length));
      expect(find.byIcon(Icons.error_outline), findsNWidgets(codes.length));
    });

    testWidgets('an unknown code gets the generic sentence, never the code', (
      tester,
    ) async {
      seed([
        (s) => s.item('Dracula', state: attention, errorCode: 'xyz-unknown-9'),
      ]);
      await open(tester);
      expect(
        find.text('Something went wrong with this download. Try again.'),
        findsOneWidget,
      );
      expect(find.textContaining('xyz-unknown-9'), findsNothing);
      // No fix identifier from the core: Remove is the only action.
      expect(find.text('Retry'), findsNothing);
      expect(find.text('Remove'), findsOneWidget);
    });
  });

  group('finished rows', () {
    testWidgets('say Added to library, open it and clear without deleting', (
      tester,
    ) async {
      seed([(s) => s.item('Walden', state: finished, percent: 100)]);
      await open(tester);
      final controller = downloadsScenario.controller;
      final entry = controller.current.single.entry;
      expect(find.text('Added to library'), findsWidgets);
      await tester.tap(find.text('Open in library'));
      await twice(tester);
      expect(controller.calls, ['open:${entry.bookId}']);
      await tester.tap(find.text('Remove from list'));
      await twice(tester);
      expect(controller.calls.last, 'clear:${entry.id}');
      // Only the list entry went; nothing asked to delete the book.
      expect(controller.calls.any((c) => c.startsWith('cancel')), isFalse);
      expect(find.text('Walden'), findsNothing);
      expect(find.text('No downloads yet'), findsOneWidget);
    });

    testWidgets('a text entry has no Open in library', (tester) async {
      seed([
        (s) => s.item('Dracula text', state: finished, kind: DownloadKind.text),
      ]);
      await open(tester);
      expect(find.text('Open in library'), findsNothing);
      expect(find.text('Remove from list'), findsOneWidget);
    });
  });

  group('controls', () {
    testWidgets('pause, resume and cancel with its confirmation', (
      tester,
    ) async {
      seed([(s) => s.item('Dracula', percent: 42)]);
      await open(tester);
      final c = downloadsScenario.controller;
      final id = c.current.single.id;
      await tester.tap(find.byKey(downloadControlKey(id, 'pause')));
      await twice(tester);
      expect(c.calls, ['pause:$id']);

      seed([(s) => s.item('Dracula', state: paused, percent: 42)]);
      await twice(tester);
      final id2 = c.current.single.id;
      await tester.tap(find.byKey(downloadControlKey(id2, 'resume')));
      await twice(tester);
      expect(c.calls.last, 'resume:$id2');

      // Cancel asks first, names the title and defaults to keeping.
      await tester.tap(find.byKey(downloadControlKey(id2, 'cancel')));
      await tester.pumpAndSettle();
      expect(find.text('Cancel Dracula?'), findsOneWidget);
      final keep = tester.widget<TextButton>(
        find.widgetWithText(TextButton, 'Keep downloading'),
      );
      expect(keep.autofocus, isTrue);
      expect(c.calls.where((x) => x.startsWith('cancel')), isEmpty);
      await tester.tap(find.text('Keep downloading'));
      await tester.pumpAndSettle();
      expect(c.calls.where((x) => x.startsWith('cancel')), isEmpty);

      // Dismissing the dialog also keeps the download.
      await tester.tap(find.byKey(downloadControlKey(id2, 'cancel')));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(c.calls.where((x) => x.startsWith('cancel')), isEmpty);

      await tester.tap(find.byKey(downloadControlKey(id2, 'cancel')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel download'));
      await tester.pumpAndSettle();
      expect(c.calls.where((x) => x.startsWith('cancel')), ['cancel:$id2']);
    });

    testWidgets('a double tap fires once', (tester) async {
      seed([(s) => s.item('Dracula', percent: 42)]);
      await open(tester);
      final c = downloadsScenario.controller..hold = Completer<void>();
      final pause = find.byKey(
        downloadControlKey(c.current.single.id, 'pause'),
      );
      await tester.tap(pause);
      await tester.tap(pause, warnIfMissed: false);
      await twice(tester);
      expect(c.calls, hasLength(1));
      c.hold!.complete();
      await twice(tester);
    });
  });

  group('empty tab', () {
    testWidgets('explains how to find books in Search and goes there', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('No downloads yet'), findsOneWidget);
      expect(find.textContaining('Search'), findsWidgets);
      await tester.tap(find.text('Go to Search'));
      await tester.pumpAndSettle();
      expect(find.byType(SearchScreen), findsOneWidget);
    });
  });

  group('plain text', () {
    testWidgets('markup shows literally and long text is clipped', (
      tester,
    ) async {
      final long = 'x' * 500;
      seed([
        (s) => s.item('<b>Dracula</b> https://evil.example', percent: 1),
        (s) => s.item(long, percent: 1, source: '<i>$long</i>'),
      ]);
      await open(tester);
      expect(find.text('<b>Dracula</b> https://evil.example'), findsOneWidget);
      final clipped = find.text('${'x' * 199}…');
      expect(clipped, findsOneWidget);
      expect(find.text(long), findsNothing);
    });
  });

  group('announcements', () {
    testWidgets('a state change once, progress only at 25% steps', (
      tester,
    ) async {
      recordAnnouncements(tester);
      final s = downloadsScenario;
      final base = s.item('Dracula', percent: 20);
      seed([(_) => base]);
      await open(tester);
      expect(searchA11y.said, isEmpty, reason: 'opening the tab is silent');
      Future<void> arrive(int bytes) async {
        s.controller.set([s.moved(base, bytes)]);
        s.clock.advance(const Duration(milliseconds: 600));
        await twice(tester);
      }

      await arrive(72000000); // 24 percent
      expect(searchA11y.said, isEmpty);
      await arrive(78000000); // 26 percent
      await arrive(79000000);
      expect(searchA11y.said, [('Dracula, 25 percent', true)]);

      final pausedItem = s.inState(base, paused);
      s.controller.set([pausedItem]);
      await twice(tester);
      s.controller.set([pausedItem]);
      await twice(tester);
      expect(searchA11y.said.map((e) => e.$1), [
        'Dracula, 25 percent',
        'Dracula, paused',
      ]);
    });

    testWidgets('waiting, needs attention and finished are each said once', (
      tester,
    ) async {
      recordAnnouncements(tester);
      final s = downloadsScenario;
      await open(tester);
      s.controller.set([
        s.item('A', state: waiting, reason: 'waiting-wifi'),
        s.item('B', state: attention, errorCode: 'verify-failed'),
        s.item('C', state: finished),
      ]);
      await twice(tester);
      // Several titles that change in one update are read as one
      // announcement, in list order.
      expect(searchA11y.said.map((e) => e.$1), [
        'A, waiting for Wi-Fi. B needs attention. The file did not match '
            'what the source promised, so it was not kept. '
            'C, added to library',
      ]);
      expect(searchA11y.said.every((e) => e.$2), isTrue, reason: 'polite');
    });
  });

  group('200% text on a 320 pt phone', () {
    for (final (theme, dark) in _themes) {
      Future<void> audit(WidgetTester tester, String name) async {
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$name overflows');
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          // The project's rule is 44 by 44 pt (not Android's 48 dp).
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          for (final node
              in tester.semantics.simulatedAccessibilityTraversal()) {
            expect(
              node.getSemanticsData().flagsCollection.isLiveRegion,
              isFalse,
              reason: 'announcements are sent once, not through live regions',
            );
          }
          await expectLater(
            find.byType(MaterialApp).first,
            matchesGoldenFile('goldens/downloads_${name}_$theme.png'),
          );
        } finally {
          handle.dispose();
        }
      }

      testWidgets('populated tab, $theme', tags: ['golden'], (tester) async {
        useDevice(tester, phone, textScale: 2, size: const Size(320, 1800));
        final s = downloadsScenario;
        final base = s.item('Dracula', percent: 42);
        s.controller.set([
          base,
          s.item(
            'Frankenstein; or, The Modern Prometheus',
            state: paused,
            percent: 40,
          ),
          s.item('Moby Dick', state: waiting, reason: 'waiting-wifi'),
          s.item('Emma', state: queued),
          s.item(
            'Persuasion',
            state: attention,
            errorCode: 'verify-failed',
            fix: 'retry',
          ),
          s.item('Walden', state: finished, percent: 100),
        ]);
        await open(tester, dark: dark);
        await audit(tester, 'populated');
        // Names the title in the spoken label.
        expect(find.bySemanticsLabel('Pause Dracula'), findsOneWidget);
        expect(
          find.bySemanticsLabel(
            'Resume Frankenstein; or, The Modern Prometheus',
          ),
          findsOneWidget,
        );
        // The footer takes room at 200%, so the last row scrolls into view.
        await tester.scrollUntilVisible(
          find.text('Persuasion'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.bySemanticsLabel('Retry Persuasion'), findsOneWidget);
        expect(find.bySemanticsLabel('Cancel Dracula'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Download now on cellular Moby Dick'),
          findsOneWidget,
        );
      });

      testWidgets('empty tab, $theme', tags: ['golden'], (tester) async {
        useDevice(tester, phone, textScale: 2, size: const Size(320, 640));
        await open(tester, dark: dark);
        await audit(tester, 'empty');
      });
    }
  });
}

/// The label and value a screen reader reads for [node] and its children.
String _spoken(SemanticsNode node) {
  final buffer = StringBuffer();
  void walk(SemanticsNode n) {
    final data = n.getSemanticsData();
    buffer
      ..write(data.label)
      ..write(', ')
      ..write(data.value)
      ..write(' ');
    n.visitChildren((c) {
      walk(c);
      return true;
    });
  }

  walk(node);
  return buffer.toString();
}
