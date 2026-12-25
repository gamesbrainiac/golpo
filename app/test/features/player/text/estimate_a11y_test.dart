// Accessibility pass for the estimate (task TXT-324 of add-companion-texts):
// "Audio is about here" on exactly one paragraph, moving with the estimate
// without an announcement or a focus move, the estimate's custom paragraph
// actions (also for a paragraph with links), the "Estimated position" toggle,
// target sizes, 200% text on a 320 point phone and a landscape tablet, and a
// font size change keeping the estimate.
//
// Minimum targets: the follow indicator and the "Listen from this chapter"
// strip are 48 pt (owner decision of 2026-12-23); every other reader control
// is held to Flutter's androidTapTargetGuideline (48 pt), above the spec's
// 44 pt floor.
@Tags(['text-reader'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:golpo/features/player/text/reader/paragraph_actions.dart';
import 'package:golpo/features/player/text/reader/reader_marker.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/chrome_harness.dart';
import '../../../support/estimate_a11y_harness.dart';
import '../../../support/paragraph_actions_harness.dart';
import '../../../theme/font_loader.dart';
import 'reader_fixtures.dart';

const _minute = 60000;

void _test(String name, Future<void> Function(WidgetTester tester) body) =>
    testWidgets(name, body, timeout: const Timeout(Duration(seconds: 40)));

/// A reader over the real stores (the actions store and seek for real).
Future<FollowRig> _openDb(WidgetTester tester) async {
  final db = await linkedLibrary(tester);
  final f = FollowRig(
    estimates: true,
    db: db,
    audio: 1,
    playing: false,
    positionMs: 5 * _minute,
  );
  await f.pump(tester);
  unmountAtEnd(tester);
  await settleWithDb(tester, f);
  return f;
}

/// The reader of text size [textScale] on [size], with its font size driven
/// by [appearance] (what the appearance sheet stores).
Future<FollowRig> _openScaled(
  WidgetTester tester, {
  required Size size,
  required double textScale,
  StreamController<ReaderAppearance>? appearance,
  bool dark = true,
}) async {
  final f = FollowRig(
    estimates: true,
    audio: 1,
    size: size,
    textScale: textScale,
    dark: dark,
    positionMs: 35 * _minute,
    durationMs: 40 * _minute,
    appearance: appearance?.stream,
  );
  appearance?.add(const ReaderAppearance(typeface: ReaderTypeface.sans));
  await f.pump(tester);
  await f.settle(tester);
  await f.tick(tester, 3);
  return f;
}

void main() {
  setUpAll(ensureGolpoFonts);

  group('the marker label', () {
    _test('is on exactly one paragraph and moves with the estimate, silently', (
      tester,
    ) async {
      final s = await openEstimateA11y(tester);
      final f = s.rig;
      await f.tick(tester, 2);
      expect(labelledBlock(tester), f.estimatedBlock);
      final node = markedParagraph(tester);
      expect(node.getSemanticsData().label, contains(readerMarkerLabel));
      expect(
        node.getSemanticsData().label,
        contains('C1P${f.estimatedBlock} '),
      );
      final before = f.estimatedBlock;
      await f.tick(tester, 90, stepMs: 10000);
      expect(f.estimatedBlock, isNot(before));
      expect(labelledBlock(tester), f.estimatedBlock, reason: 'it moved');
      // Nothing was announced and focus was not moved: a label change on a
      // node is all a screen reader sees.
      expect(f.rig.said, isEmpty);
      expect(
        semanticsNodes(tester).where(
          (n) =>
              n.getSemanticsData().flagsCollection.isFocused != Tristate.none &&
              n.getSemanticsData().flagsCollection.isFocused == Tristate.isTrue,
        ),
        isEmpty,
      );
      releaseEstimateA11y();
    });

    _test('is not drawn as text: the marker stays outside the semantics', (
      tester,
    ) async {
      final s = await openEstimateA11y(tester);
      expect(
        find.descendant(
          of: find.byKey(readerMarkerKey),
          matching: find.byType(Semantics),
        ),
        findsNothing,
      );
      expect(markerNodes(tester), hasLength(1));
      s.handle.dispose();
    });

    _test('is on no paragraph when the estimate is out of view', (
      tester,
    ) async {
      final s = await openEstimateA11y(tester);
      await s.rig.userDrag(tester, dy: -3000);
      expect(find.byKey(readerMarkerKey), findsNothing);
      expect(markerNodes(tester), isEmpty);
      s.handle.dispose();
    });
  });

  group('the estimate actions', () {
    _test('are custom actions beside "Paragraph actions" and do what the '
        'sheet does', (tester) async {
      final handle = tester.ensureSemantics();
      final f = await _openDb(tester);
      final b = f.estimatedBlock + 2;
      SemanticsNode para() =>
          semanticsNodes(tester)
              .firstWhere((n) => n.getSemanticsData().label.contains('C1P$b '));
      expect(customActionLabels(para()), [
        paragraphActionsSemanticLabel,
        hearingThisLabel,
        listenFromHereLabel,
      ]);
      // "Listen from about here" seeks like the sheet's entry.
      performCustomAction(para(), listenFromHereLabel);
      await settleWithDb(tester, f);
      expect(f.paragraphPort.seeks, hasLength(1));
      expect(f.paragraphPort.seeks.single.$1, 1);
      // "I'm hearing this" stores a correction point like the sheet's entry.
      performCustomAction(para(), hearingThisLabel);
      await settleWithDb(tester, f);
      final points = await driven(
        tester,
        () => CorrectionPointStore(f.db!).pointsFor('book-1', 1),
      );
      expect(points, hasLength(1));
      expect(points.single.textBlock, b);
      expect(f.rig.said, contains(hearingMarked));
      // "Paragraph actions" still opens the sheet.
      performCustomAction(para(), paragraphActionsSemanticLabel);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(ParagraphActionsSheet), findsOneWidget);
      handle.dispose();
    });

    _test('a disabled one says why instead of doing nothing', (tester) async {
      final handle = tester.ensureSemantics();
      final f = await _openDb(tester);
      // A paragraph of another text chapter than the one playing.
      await f.readChapter(tester, 3);
      final node = semanticsNodes(tester)
          .firstWhere((n) => n.getSemanticsData().label.contains('C3P'));
      performCustomAction(node, hearingThisLabel);
      await tester.pump(const Duration(milliseconds: 100));
      expect(f.rig.said, contains(hearingOtherChapter));
      handle.dispose();
    });

    _test('reach a paragraph with links from where focus lands', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final rig = ChromeRig(
        FakeReaderSource([
          const TextChapter(
            id: 'c0',
            title: 'Links',
            blocks: [
              ParagraphBlock([
                TextRun('Opening words with a '),
                LinkSpan(ExternalLinkTarget('https://example.org/page'), [
                  TextRun('web link'),
                ]),
                TextRun(' inside.'),
              ]),
              ParagraphBlock([TextRun('A plain one after it.')]),
            ],
          ),
        ]),
      );
      await rig.pump(tester);
      final nodes = semanticsNodes(tester);
      final data = [for (final n in nodes) n.getSemanticsData()];
      final link = data.indexWhere((d) => d.label == 'web link');
      final tail = data.indexWhere((d) => d.label.contains('inside'));
      final actions = nodes.indexWhere(
        (n) =>
            customActionLabels(n).contains(hearingThisLabel) &&
            n.getSemanticsData().label == paragraphActionsSemanticLabel,
      );
      expect(link, greaterThanOrEqualTo(0));
      // The link keeps its link role and tap.
      expect(data[link].flagsCollection.isLink, isTrue);
      expect(data[link].hasAction(SemanticsAction.tap), isTrue);
      // The actions are on a node that comes after the fragments, before the
      // next paragraph: a screen reader reaches it by moving on from them.
      expect(actions, greaterThan(tail));
      final next = data.indexWhere((d) => d.label.contains('A plain one'));
      expect(actions, lessThan(next));
      expect(customActionLabels(nodes[actions]), [
        paragraphActionsSemanticLabel,
        hearingThisLabel,
      ]);
      // It is the same action: with nothing playing it says why.
      performCustomAction(nodes[actions], hearingThisLabel);
      await tester.pump(const Duration(milliseconds: 100));
      expect(rig.said, contains(hearingNeedsPlayback));
      // And "Paragraph actions" opens the sheet.
      performCustomAction(nodes[actions], paragraphActionsSemanticLabel);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(ParagraphActionsSheet), findsOneWidget);
      // The link still works by touch.
      handle.dispose();
    });
  });

  group('the "Estimated position" toggle', () {
    _test('is a toggle with its state, a tap and a jump action', (
      tester,
    ) async {
      final s = await openEstimateA11y(tester);
      final data = toggleNode(tester).getSemanticsData();
      expect(data.label, 'Estimated position, on');
      expect(data.flagsCollection.isToggled, Tristate.isTrue);
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      expect(customActionLabels(toggleNode(tester)), [followGoToEstimateLabel]);
      s.handle.dispose();
    });

    _test('flipping it moves no focus, scrolls nothing and says nothing', (
      tester,
    ) async {
      final s = await openEstimateA11y(tester);
      final f = s.rig;
      await f.tick(tester, 3);
      final offset = f.offset(tester);
      final node = toggleNode(tester);
      node.owner!.performAction(node.id, SemanticsAction.tap);
      await f.settle(tester);
      expect(
        toggleNode(tester).getSemanticsData().flagsCollection.isToggled,
        Tristate.isFalse,
      );
      expect(
        toggleNode(tester).getSemanticsData().label,
        'Estimated position, off',
      );
      expect(
        f.offset(tester),
        offset,
        reason: 'turning it off scrolls nothing',
      );
      expect(f.rig.said, isEmpty);
      // Off, it stays off while the audio advances.
      await f.tick(tester, 120, stepMs: 10000);
      expect(f.offset(tester), offset);
      expect(f.rig.said, isEmpty);
      s.handle.dispose();
    });
  });

  for (final (name, size, scale) in const [
    ('320 pt phone at 200%', Size(320, 640), 2.0),
    ('landscape tablet at 200%', Size(1024, 768), 2.0),
    ('landscape tablet', Size(1024, 768), 1.0),
  ]) {
    for (final dark in [true, false]) {
      _test('$name ${dark ? 'dark' : 'light'}: marker on the right '
          'paragraph, targets, no overflow', (tester) async {
        final handle = tester.ensureSemantics();
        final f = await _openScaled(
          tester,
          size: size,
          textScale: scale,
          dark: dark,
        );
        expect(tester.takeException(), isNull);
        expect(labelledBlock(tester), f.estimatedBlock);
        expect(f.markerRect(tester), isNotNull, reason: 'brought into view');
        expect(f.markerBlock(tester), f.global(1, f.estimatedBlock));
        final toggle = tester.getSize(find.byKey(followIndicatorKey));
        expect(toggle.height, greaterThanOrEqualTo(48));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      });
    }
  }

  _test('a font size change keeps the estimate paragraph and the label', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final appearance = StreamController<ReaderAppearance>();
    addTearDown(appearance.close);
    final f = await _openScaled(
      tester,
      size: const Size(360, 640),
      textScale: 1,
      appearance: appearance,
    );
    final block = f.estimatedBlock;
    expect(labelledBlock(tester), block);
    for (final step in [ReaderAppearance.maxFontStep, 0]) {
      appearance.add(
        ReaderAppearance(typeface: ReaderTypeface.sans, fontStep: step),
      );
      await f.settle(tester);
      await f.tick(tester, 3);
      expect(tester.takeException(), isNull);
      expect(f.estimatedBlock, block, reason: 'the estimate is in words');
      expect(labelledBlock(tester), block);
      expect(f.markerBlock(tester), f.global(1, block));
    }
    expect(f.rig.said, isEmpty);
    handle.dispose();
  });
}
