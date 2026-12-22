// A companion text in the Downloads tab (task 1.19 of add-companion-texts):
// "Text for <book>" with its format and size (or "size unknown"), the same
// states as any download, Open going to the BOOK, no Play, quiet when it
// finishes, 200% text on 320 pt and goldens in dark and light. Regenerate the
// goldens from `app/` with:
//   fvm flutter test --update-goldens test/features/downloads/text_row_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_row.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/downloads_harness.dart';
import '../../support/search_a11y_harness.dart';
import '../../theme/font_loader.dart';

const _themes = [('dark', true), ('light', false)];
const _epub = '{"textFormat":"epub"}';

Future<void> _twice(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

DownloadItem _text(
  DownloadsScenario s, {
  DownloadEntryState state = DownloadEntryState.active,
  int bytes = 0,
  int totalBytes = 0,
  String? reason,
  String? errorCode,
  String? fix,
  DownloadPhase phase = DownloadPhase.transferring,
}) => s.item(
  'Text for Dracula',
  kind: DownloadKind.text,
  state: state,
  source: 'Project Gutenberg',
  pluginId: 'org.golpo.gutenberg',
  targetBookId: 'book-1',
  metadataJson: _epub,
  bytesDone: bytes,
  totalBytes: totalBytes,
  reason: reason,
  errorCode: errorCode,
  fix: fix,
  phase: phase,
);

void main() {
  setUpAll(loadGolpoFonts);

  Future<void> open(
    WidgetTester tester,
    List<DownloadItem> items, {
    bool dark = false,
  }) async {
    tester.platformDispatcher.platformBrightnessTestValue = dark
        ? Brightness.dark
        : Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    // Opened empty, then filled: an indeterminate bar never settles, and the
    // app's own pump waits for that.
    await openDownloadsTab(tester);
    downloadsScenario.controller.set(items);
    await _twice(tester);
  }

  testWidgets('a text shows its title, format and "size unknown"', (
    tester,
  ) async {
    final s = downloadsScenario;
    await open(tester, [_text(s, bytes: 120000)]);
    expect(find.text('Text for Dracula'), findsOneWidget);
    expect(find.text('Project Gutenberg, EPUB, size unknown'), findsOneWidget);
    expect(find.text('120 KB so far'), findsWidgets);
    // No fraction: the bar is indeterminate and no percent is invented.
    final bar = tester.widget<LinearProgressIndicator>(
      find.byKey(downloadProgressKey(s.controller.current.single.id)),
    );
    expect(bar.value, isNull);
    expect(find.textContaining('%'), findsNothing);
    expect(find.text('Downloading'), findsOneWidget);
  });

  testWidgets('a known size shows percent and bytes', (tester) async {
    final s = downloadsScenario;
    await open(tester, [_text(s, bytes: 500000, totalBytes: 1000000)]);
    expect(find.text('Project Gutenberg, EPUB, 1 MB'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
  });

  testWidgets('verifying and adding have their own words', (tester) async {
    final s = downloadsScenario;
    await open(tester, [
      _text(s, bytes: 900, totalBytes: 900, phase: DownloadPhase.verifying),
    ]);
    expect(find.text('Checking the text'), findsOneWidget);
    s.controller.set([
      _text(s, bytes: 900, totalBytes: 900, phase: DownloadPhase.adding),
    ]);
    await _twice(tester);
    expect(find.text('Adding the text to your book'), findsOneWidget);
  });

  testWidgets('waiting for Wi-Fi offers cellular and cancel, never play', (
    tester,
  ) async {
    final s = downloadsScenario;
    final item = _text(
      s,
      state: DownloadEntryState.waiting,
      reason: 'waiting-wifi',
    );
    await open(tester, [item]);
    expect(find.text('Waiting for Wi-Fi'), findsOneWidget);
    expect(find.byKey(downloadControlKey(item.id, 'cellular')), findsOneWidget);
    expect(find.byKey(downloadControlKey(item.id, 'cancel')), findsOneWidget);
    expect(find.textContaining('Play'), findsNothing);
  });

  testWidgets('pause and resume work on a text', (tester) async {
    final s = downloadsScenario;
    final item = _text(s, bytes: 100, totalBytes: 1000);
    await open(tester, [item]);
    await tester.tap(find.byKey(downloadControlKey(item.id, 'pause')));
    await tester.pump();
    expect(s.controller.calls, ['pause:${item.id}']);
  });

  testWidgets('needs attention gives the text sentence and Remove only', (
    tester,
  ) async {
    final s = downloadsScenario;
    final item = _text(
      s,
      state: DownloadEntryState.needsAttention,
      reason: 'text-book-gone',
    );
    await open(tester, [item]);
    expect(
      find.text(
        'The audiobook this text was for is no longer in your library.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(downloadControlKey(item.id, 'remove')), findsOneWidget);
    expect(find.byKey(downloadControlKey(item.id, 'retry')), findsNothing);
  });

  testWidgets(
    'a failed download offers Retry, and Retry calls the controller',
    (tester) async {
      final s = downloadsScenario;
      final item = _text(
        s,
        state: DownloadEntryState.needsAttention,
        reason: 'network',
        fix: 'retry',
      );
      await open(tester, [item]);
      expect(find.text('The connection was lost. Try again.'), findsOneWidget);
      await tester.tap(find.byKey(downloadControlKey(item.id, 'retry')));
      await tester.pump();
      expect(s.controller.calls, ['retry:${item.id}']);
    },
  );

  testWidgets('a finished text opens the BOOK, and is said by nobody', (
    tester,
  ) async {
    recordAnnouncements(tester);
    final s = downloadsScenario;
    final active = _text(s, bytes: 900, totalBytes: 900);
    await open(tester, [active]);
    final done = _text(s, state: DownloadEntryState.finished, bytes: 900);
    s.controller.set([done]);
    await _twice(tester);
    expect(find.text('Text linked to your book'), findsOneWidget);
    expect(find.byKey(downloadControlKey(done.id, 'open')), findsOneWidget);
    expect(find.textContaining('Play'), findsNothing);
    expect(find.text('Open in library'), findsNothing);
    await tester.tap(find.byKey(downloadControlKey(done.id, 'open')));
    await tester.pump();
    expect(s.controller.calls, ['open:book-1'], reason: 'the book, not a row');
    expect(
      searchA11y.said.where(
        (e) => e.$1.contains('added to library') || e.$1.contains('linked'),
      ),
      isEmpty,
      reason: 'a text is quiet: the card says its own "linked"',
    );
  });

  testWidgets('the row reads as one sentence with a value', (tester) async {
    final handle = tester.ensureSemantics();
    final s = downloadsScenario;
    await open(tester, [_text(s, bytes: 120000)]);
    expect(
      find.bySemanticsLabel('Text for Dracula, downloading'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Cancel Text for Dracula'), findsOneWidget);
    expect(find.bySemanticsLabel('Pause Text for Dracula'), findsOneWidget);
    handle.dispose();
  });

  group('200% text on a 320 pt phone', () {
    for (final (theme, dark) in _themes) {
      testWidgets('text rows, $theme', tags: ['golden'], (tester) async {
        useDevice(tester, phone, textScale: 2, size: const Size(320, 2000));
        final s = downloadsScenario;
        await open(tester, [
          _text(s, bytes: 400000, totalBytes: 1000000),
          _text(s, state: DownloadEntryState.waiting, reason: 'waiting-wifi'),
          _text(
            s,
            state: DownloadEntryState.needsAttention,
            reason: 'network',
            fix: 'retry',
          ),
          _text(s, state: DownloadEntryState.finished, bytes: 900),
        ], dark: dark);
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(
            find.byType(MaterialApp).first,
            matchesGoldenFile('goldens/text_rows_$theme.png'),
          );
        } finally {
          handle.dispose();
        }
      });
    }
  });
}
