// The Companion text card while a text downloads (task 1.19 of
// add-companion-texts): the manager's entry for the book merged with the
// service's state into ONE card state (progress, waiting reasons, failure
// with Retry and Cancel, the hand-over to "linked" without a flicker),
// "Download again" answers, accessibility at 200% text on 320 pt and goldens
// in dark and light. Regenerate the goldens from `app/` with:
//   fvm flutter test --update-goldens test/features/companion_text/text_download_ui_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';
import 'package:golpo/features/companion_text/text_download_card.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/downloads_harness.dart';
import '../../theme/font_loader.dart';
import 'fake_card_port.dart';

DownloadItem _item(
  DownloadsScenario s, {
  DownloadEntryState state = DownloadEntryState.active,
  int bytes = 0,
  int total = 0,
  String? reason,
  String? fix,
  DownloadPhase phase = DownloadPhase.transferring,
  String book = 'b1',
}) => s.item(
  'Text for Dracula',
  kind: DownloadKind.text,
  state: state,
  source: 'Project Gutenberg',
  targetBookId: book,
  metadataJson: '{"textFormat":"epub"}',
  bytesDone: bytes,
  totalBytes: total,
  reason: reason,
  fix: fix,
  phase: phase,
);

class _Rig {
  _Rig(this.port) : s = downloadsScenario;

  final FakeCardPort port;
  final DownloadsScenario s;
}

Future<_Rig> _pump(
  WidgetTester tester, {
  CompanionCardState service = const CardUnlinked(),
  List<DownloadItem> items = const [],
  bool dark = true,
  double textScale = 1,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final rig = _Rig(FakeCardPort(service));
  rig.s.controller.set(items);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        companionTextCardPortProvider.overrideWithValue(rig.port),
        downloadsControllerProvider.overrideWithValue(rig.s.controller),
        companionTextReadProvider.overrideWithValue(null),
      ],
      child: MaterialApp(
        theme: dark ? GolpoTheme.dark() : GolpoTheme.light(),
        debugShowCheckedModeBanner: false,
        builder: (context, page) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: page!,
        ),
        home: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(16),
            child: CompanionTextCard(bookId: 'b1'),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return rig;
}

void main() {
  setUpAll(loadGolpoFonts);

  group('the card shows the download', () {
    testWidgets('unknown size: indeterminate bar and Cancel', (tester) async {
      final rig = await _pump(tester, items: [_item(downloadsScenario)]);
      expect(find.text('Downloading the text'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byKey(companionProgressKey),
      );
      expect(bar.value, isNull);
      await tester.tap(find.byKey(companionCancelKey));
      await tester.pump();
      expect(rig.s.controller.calls, [
        'cancel:${rig.s.controller.cancelledId}',
      ]);
      expect(rig.port.calls, isEmpty, reason: 'the entry is the manager\'s');
    });

    testWidgets('known size: progress as a value', (tester) async {
      final handle = tester.ensureSemantics();
      final s = downloadsScenario;
      await _pump(tester, items: [_item(s, bytes: 500, total: 1000)]);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byKey(companionProgressKey),
      );
      expect(bar.value, 0.5);
      expect(
        find.semantics.byValue('50 percent'),
        findsOneWidget,
        reason: 'progress is exposed as a value',
      );
      handle.dispose();
    });

    testWidgets('waiting for Wi-Fi names the reason and offers cellular', (
      tester,
    ) async {
      final s = downloadsScenario;
      final item = _item(
        s,
        state: DownloadEntryState.waiting,
        reason: 'waiting-wifi',
      );
      final rig = await _pump(tester, items: [item]);
      expect(find.text('Waiting for Wi-Fi'), findsOneWidget);
      await tester.tap(find.byKey(companionCellularKey));
      await tester.pump();
      expect(rig.s.controller.calls, ['cellular:${item.id}']);
    });

    testWidgets('waiting for network and for space say so', (tester) async {
      final s = downloadsScenario;
      await _pump(
        tester,
        items: [
          _item(
            s,
            state: DownloadEntryState.waiting,
            reason: 'waiting-network',
          ),
        ],
      );
      expect(find.text('Waiting for network'), findsOneWidget);
      expect(find.byKey(companionCellularKey), findsNothing);
      s.controller.set([
        _item(s, state: DownloadEntryState.waiting, reason: 'low-storage'),
      ]);
      await tester.pump();
      await tester.pump();
      expect(find.text('Not enough storage'), findsOneWidget);
    });

    testWidgets('checking and adding have their own words', (tester) async {
      final s = downloadsScenario;
      await _pump(
        tester,
        items: [_item(s, bytes: 9, total: 9, phase: DownloadPhase.verifying)],
      );
      expect(find.text('Checking the text'), findsOneWidget);
      s.controller.set([
        _item(s, bytes: 9, total: 9, phase: DownloadPhase.adding),
      ]);
      await tester.pump();
      await tester.pump();
      expect(find.text('Adding the text to your book'), findsOneWidget);
    });

    testWidgets('a failure has its sentence, Retry and Cancel', (tester) async {
      final s = downloadsScenario;
      final item = _item(
        s,
        state: DownloadEntryState.needsAttention,
        reason: 'network',
        fix: 'retry',
      );
      final rig = await _pump(tester, items: [item]);
      expect(find.text('The connection was lost. Try again.'), findsOneWidget);
      await tester.tap(find.byKey(companionRetryKey));
      await tester.pump();
      expect(rig.s.controller.calls, ['retry:${item.id}']);
      await tester.tap(find.byKey(companionCancelKey));
      await tester.pump();
      expect(rig.s.controller.calls.last, 'cancel:${item.id}');
    });

    testWidgets('a failure retrying cannot cure offers only Cancel', (
      tester,
    ) async {
      final s = downloadsScenario;
      await _pump(
        tester,
        items: [
          _item(
            s,
            state: DownloadEntryState.needsAttention,
            reason: 'text-drm',
            fix: 'remove',
          ),
        ],
      );
      expect(
        find.text('This text is protected and cannot be opened.'),
        findsOneWidget,
      );
      expect(find.byKey(companionRetryKey), findsNothing);
      expect(find.byKey(companionCancelKey), findsOneWidget);
      // Nothing else can start a second text meanwhile.
      expect(find.byKey(companionFindKey), findsNothing);
    });

    testWidgets('another book\'s download is not shown', (tester) async {
      await _pump(tester, items: [_item(downloadsScenario, book: 'other')]);
      expect(find.byKey(companionFindKey), findsOneWidget);
      expect(find.text('Downloading the text'), findsNothing);
    });
  });

  group('one source of truth', () {
    test('a running conversion wins, then the download, then the stored', () {
      const download = CardDownloading(entryId: 'e');
      expect(
        mergeCardState(const CardConverting(), download),
        isA<CardConverting>(),
      );
      expect(
        mergeCardState(const CardUnlinked(), download),
        isA<CardDownloading>(),
      );
      expect(mergeCardState(const CardUnlinked(), null), isA<CardUnlinked>());
    });

    testWidgets('downloading hands over to linked with no state between', (
      tester,
    ) async {
      final s = downloadsScenario;
      final item = _item(s, bytes: 9, total: 9, phase: DownloadPhase.adding);
      final rig = await _pump(tester, items: [item]);
      final seen = <Type>[];
      final container = ProviderScope.containerOf(
        tester.element(find.byType(CompanionTextCard)),
      );
      container.listen(companionCardStateProvider('b1'), (_, next) {
        final v = next.value;
        if (v != null) seen.add(v.runtimeType);
      }, fireImmediately: true);
      // The hand-off links the text first (the card's stored state turns
      // linked) while the entry is still being finished...
      rig.port.emit(const CardLinked(dracula));
      await tester.pump();
      expect(find.text('Adding the text to your book'), findsOneWidget);
      // ...then the entry ends.
      s.controller.set([
        _item(s, state: DownloadEntryState.finished, bytes: 9, total: 9),
      ]);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(companionReadKey), findsOneWidget);
      expect(seen, isNot(contains(CardUnlinked)));
      expect(seen.last, CardLinked);
    });

    testWidgets('a failure, Retry and then linked', (tester) async {
      final s = downloadsScenario;
      final failed = _item(
        s,
        state: DownloadEntryState.needsAttention,
        reason: 'network',
        fix: 'retry',
      );
      final rig = await _pump(tester, items: [failed]);
      expect(find.byKey(companionRetryKey), findsOneWidget);
      s.controller.set([_item(s, bytes: 1, total: 9)]);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(companionRetryKey), findsNothing);
      expect(find.text('Downloading the text'), findsOneWidget);
      rig.port.emit(const CardLinked(dracula));
      s.controller.set(const []);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(companionReadKey), findsOneWidget);
    });
  });

  group('Download again', () {
    testWidgets('a source that is gone says so in one plain sentence', (
      tester,
    ) async {
      final rig = await _pump(
        tester,
        service: const CardFileMissing(dracula, 'Download again'),
      );
      rig.port.result = CardActionResult.sourceGone;
      await tester.tap(find.byKey(companionFixKey));
      await tester.pump();
      expect(rig.port.calls, ['fix']);
      expect(
        find.text(
          'This text is no longer offered by its source. Add the file again '
          'instead.',
        ),
        findsOneWidget,
      );
    });
  });

  group('200% text on a 320 pt phone', () {
    for (final (theme, dark) in [('dark', true), ('light', false)]) {
      testWidgets('downloading, $theme', tags: ['golden'], (tester) async {
        final handle = tester.ensureSemantics();
        await _pump(
          tester,
          items: [_item(downloadsScenario, bytes: 400, total: 1000)],
          dark: dark,
          textScale: 2,
          size: const Size(320, 900),
        );
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        expect(find.bySemanticsLabel('Cancel: Downloading the text'), findsOne);
        await expectLater(
          find.byType(MaterialApp).first,
          matchesGoldenFile('goldens/text_card_downloading_$theme.png'),
        );
        handle.dispose();
      });

      testWidgets('failed, $theme', tags: ['golden'], (tester) async {
        final handle = tester.ensureSemantics();
        await _pump(
          tester,
          items: [
            _item(
              downloadsScenario,
              state: DownloadEntryState.needsAttention,
              reason: 'network',
              fix: 'retry',
            ),
          ],
          dark: dark,
          textScale: 2,
          size: const Size(320, 900),
        );
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(
          find.byType(MaterialApp).first,
          matchesGoldenFile('goldens/text_card_failed_$theme.png'),
        );
        handle.dispose();
      });
    }
  });
}
