// The Companion text card (task TXT-114 of add-companion-texts): every state
// and action against a fake port, accessibility at 200% text on 320 pt, and
// goldens in dark and light. Regenerate the goldens from `app/` with:
//   fvm flutter test --update-goldens test/features/companion_text/card_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/library_book_detail_screen.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/font_loader.dart';
import '../book_detail/library_book_harness.dart';
import 'fake_card_port.dart';

Future<void> _pump(
  WidgetTester tester,
  FakeCardPort port, {
  bool dark = true,
  double textScale = 1,
  Size size = const Size(390, 844),
  void Function(String)? onRead,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        companionTextCardPortProvider.overrideWithValue(port),
        companionCardBookTitleProvider.overrideWith(
          (ref, id) async => 'Dracula',
        ),
        companionTextReadProvider.overrideWithValue(
          onRead == null ? null : (context, id) async => onRead(id),
        ),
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
}

Future<void> _tap(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.tap(find.byKey(key));
  await tester.pump();
}

void main() {
  setUpAll(loadGolpoFonts);

  testWidgets('the card sits after Play and before the chapters', (
    tester,
  ) async {
    final book = await seedChapteredBook();
    await openLibraryBook(
      tester,
      book,
      overrides: [
        companionTextCardPortProvider.overrideWithValue(
          FakeCardPort(const CardLinked(dracula)),
        ),
      ],
    );
    await tester.pump();
    final card = tester.getTopLeft(find.byKey(companionCardKey)).dy;
    expect(find.byKey(libraryBookSlotKey), findsOneWidget);
    expect(
      card,
      greaterThan(tester.getTopLeft(find.byKey(libraryBookPlayKey)).dy),
    );
    // The linked card is taller with its review action: the chapters list
    // is built lazily below it.
    await tester.scrollUntilVisible(find.text('Chapters (3)'), 200);
    expect(
      tester.getTopLeft(find.byKey(companionCardKey)).dy,
      lessThan(tester.getTopLeft(find.text('Chapters (3)')).dy),
    );
  });

  group('unlinked', () {
    testWidgets('offers Find a text and Add a file and no Read', (
      tester,
    ) async {
      await _pump(tester, FakeCardPort());
      expect(find.text('Companion text'), findsOneWidget);
      expect(find.text('Find a text'), findsOneWidget);
      expect(find.text('Add a file'), findsOneWidget);
      expect(find.text('Read'), findsNothing);
    });

    testWidgets('the actions call the port', (tester) async {
      final port = FakeCardPort();
      await _pump(tester, port);
      await _tap(tester, companionFindKey);
      await _tap(tester, companionAddFileKey);
      expect(port.calls, ['findText', 'addFile']);
    });

    testWidgets('the unwired port says not available yet', (tester) async {
      final port = FakeCardPort()..result = CardActionResult.notAvailable;
      await _pump(tester, port);
      await _tap(tester, companionFindKey);
      expect(find.text('This is not available yet.'), findsOneWidget);
    });

    testWidgets('the unwired port shows the unlinked card', (tester) async {
      // The app's default is the real port (task 1.28, wiring_test.dart).
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            companionTextCardPortProvider.overrideWithValue(
              const UnwiredCompanionTextCardPort(),
            ),
          ],
          child: MaterialApp(
            theme: GolpoTheme.dark(),
            home: const Scaffold(body: CompanionTextCard(bookId: 'b1')),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(companionAddFileKey));
      await tester.pump();
      expect(find.text('Find a text'), findsOneWidget);
      expect(find.text('This is not available yet.'), findsOneWidget);
    });

    testWidgets('a double tap starts one action', (tester) async {
      final port = FakeCardPort()..hold = Completer<void>();
      await _pump(tester, port);
      await tester.tap(find.byKey(companionAddFileKey));
      await tester.tap(find.byKey(companionFindKey));
      await tester.pump();
      expect(port.calls, ['addFile']);
      port.hold!.complete();
      await tester.pump();
    });
  });

  group('linked', () {
    testWidgets('shows title, source, size, summary and the three actions', (
      tester,
    ) async {
      await _pump(tester, FakeCardPort(const CardLinked(dracula)));
      expect(find.text('Dracula'), findsOneWidget);
      expect(find.text('Project Gutenberg'), findsOneWidget);
      expect(find.text('EPUB · 1.1 MB'), findsOneWidget);
      expect(find.text('24 of 24 audio chapters matched'), findsOneWidget);
      expect(find.text('Read'), findsOneWidget);
      expect(find.text('Change'), findsOneWidget);
      expect(find.text('Unlink'), findsOneWidget);
      expect(find.text('Find a text'), findsNothing);
    });

    testWidgets('Read calls the seam, or says not available yet', (
      tester,
    ) async {
      final read = <String>[];
      await _pump(
        tester,
        FakeCardPort(const CardLinked(dracula)),
        onRead: read.add,
      );
      await _tap(tester, companionReadKey);
      expect(read, ['b1']);

      await _pump(tester, FakeCardPort(const CardLinked(dracula)));
      await _tap(tester, companionReadKey);
      expect(find.text('This is not available yet.'), findsOneWidget);
    });

    testWidgets('Change calls the port', (tester) async {
      final port = FakeCardPort(const CardLinked(dracula));
      await _pump(tester, port);
      await _tap(tester, companionChangeKey);
      expect(port.calls, ['change']);
    });

    testWidgets('is read as one sentence with separate named actions', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        FakeCardPort(const CardLinked(dracula)),
        textScale: 2,
        size: const Size(320, 700),
      );
      expect(
        find.bySemanticsLabel(
          'Dracula, Project Gutenberg, 1.1 MB, 24 of 24 audio chapters matched',
        ),
        findsOneWidget,
      );
      for (final (key, label) in [
        (companionReadKey, 'Read Dracula'),
        (companionChangeKey, 'Change the text Dracula'),
        (companionUnlinkKey, 'Unlink Dracula'),
      ]) {
        await tester.ensureVisible(find.byKey(key));
        final size = tester.getSize(find.byKey(key));
        expect(size.height, greaterThanOrEqualTo(44));
        expect(size.width, greaterThanOrEqualTo(44));
        expect(tester.getSemantics(find.byKey(key)).label, label);
      }
      final headings = tester.semantics.simulatedAccessibilityTraversal().where(
        (n) => n.flagsCollection.isHeader,
      );
      expect(headings.length, 1);
      handle.dispose();
    });

    testWidgets('long book-supplied text is plain and truncated', (
      tester,
    ) async {
      final long = LinkedTextView(
        title: '<b>${'x' * 500}</b>',
        formatLabel: 'TXT',
        sourceLabel: 'y' * 500,
        sizeLabel: '2 MB',
      );
      await _pump(tester, FakeCardPort(CardLinked(long)));
      expect(find.textContaining('<b>'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(find.textContaining('x' * 201), findsNothing);
    });
  });

  group('unlink', () {
    Future<FakeCardPort> open(WidgetTester tester) async {
      final port = FakeCardPort(const CardLinked(dracula));
      await _pump(tester, port);
      await _tap(tester, companionUnlinkKey);
      await tester.pumpAndSettle();
      return port;
    }

    testWidgets('the dialog offers Cancel, Keep file and Delete file and says '
        'what each does', (tester) async {
      await open(tester);
      expect(find.byKey(companionUnlinkDialogKey), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Keep file'), findsOneWidget);
      expect(find.text('Delete file'), findsOneWidget);
      expect(find.textContaining('remembered if you link it'), findsOneWidget);
      expect(find.textContaining('cannot be undone'), findsOneWidget);
    });

    testWidgets('Cancel is the default and changes nothing', (tester) async {
      final port = await open(tester);
      final cancel = tester.widget<TextButton>(
        find.byKey(companionUnlinkCancelKey),
      );
      expect(cancel.autofocus, isTrue);
      await tester.tap(find.byKey(companionUnlinkCancelKey));
      await tester.pumpAndSettle();
      expect(port.calls, isEmpty);
      expect(find.byKey(companionUnlinkDialogKey), findsNothing);
    });

    testWidgets('Keep file and Delete file unlink with their choice', (
      tester,
    ) async {
      var port = await open(tester);
      await tester.tap(find.byKey(companionUnlinkKeepKey));
      await tester.pumpAndSettle();
      expect(port.calls, ['unlink:keepFile']);

      port = await open(tester);
      await tester.tap(find.byKey(companionUnlinkDeleteKey));
      await tester.pumpAndSettle();
      expect(port.calls, ['unlink:deleteFile']);
    });

    testWidgets('a double tap on Unlink opens one dialog', (tester) async {
      final port = FakeCardPort(const CardLinked(dracula));
      await _pump(tester, port);
      await tester.tap(find.byKey(companionUnlinkKey));
      await tester.tap(find.byKey(companionUnlinkKey), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byKey(companionUnlinkDialogKey), findsOneWidget);
    });

    testWidgets('a double tap on Keep file unlinks once', (tester) async {
      final port = FakeCardPort(const CardLinked(dracula))
        ..hold = Completer<void>();
      await _pump(tester, port);
      await _tap(tester, companionUnlinkKey);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(companionUnlinkKeepKey));
      await tester.pump();
      await tester.tap(find.byKey(companionUnlinkKey), warnIfMissed: false);
      await tester.pump();
      expect(port.calls, ['unlink:keepFile']);
      port.hold!.complete();
      await tester.pumpAndSettle();
    });
  });

  group('other states', () {
    testWidgets('converting shows progress as a value and can be cancelled', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final port = FakeCardPort(const CardConverting(fraction: 0.4));
      await _pump(tester, port);
      expect(find.text('Preparing the text'), findsOneWidget);
      final node = tester.semantics
          .simulatedAccessibilityTraversal()
          .firstWhere(
            (n) => n.label == 'Preparing the text',
            orElse: () => throw StateError(
              tester.semantics
                  .simulatedAccessibilityTraversal()
                  .map((n) => '[${n.label}|${n.value}]')
                  .join(),
            ),
          );
      expect(node.value, '40 percent');
      await _tap(tester, companionCancelKey);
      expect(port.calls, ['cancel']);
      handle.dispose();
    });

    testWidgets('downloading shows progress, and waiting for network', (
      tester,
    ) async {
      final port = FakeCardPort(const CardDownloading(fraction: 0.25));
      await _pump(tester, port);
      expect(find.text('Downloading the text'), findsOneWidget);
      port.emit(const CardDownloading(waiting: true));
      await tester.pump();
      expect(find.text('Waiting for network'), findsOneWidget);
    });

    testWidgets('file missing shows the action for its source, and Unlink', (
      tester,
    ) async {
      final port = FakeCardPort(
        CardFileMissing(dracula, MissingFileAction.downloadAgain.label),
      );
      await _pump(tester, port);
      expect(find.text('Text file missing'), findsOneWidget);
      await _tap(tester, companionFixKey);
      expect(port.calls, ['fix']);
      expect(find.text('Unlink'), findsOneWidget);
      port.emit(CardFileMissing(dracula, MissingFileAction.addFileAgain.label));
      await tester.pump();
      expect(find.text('Add the file again'), findsOneWidget);
    });

    testWidgets('each failure is one plain sentence, with a way back', (
      tester,
    ) async {
      final port = FakeCardPort();
      await _pump(tester, port);
      await tester.pump();
      final cases = <CardFailure, String>{
        const CardFailure(CardFailureKind.drm):
            'This book is protected by DRM and cannot be used in Golpo.',
        const CardFailure(CardFailureKind.unsupported):
            'Golpo can link EPUB, MOBI and TXT files',
        const CardFailure(CardFailureKind.tooLarge):
            'This file is too large to link (limit 104.9 MB).',
        const CardFailure(
          CardFailureKind.noSpace,
          neededBytes: 3200000,
          availableBytes: 1100000,
        ): 'There is not enough space: 3.2 MB is needed and 1.1 MB is '
            'available.',
        const CardFailure(CardFailureKind.unreadable):
            'This book could not be read.',
      };
      for (final MapEntry(:key, :value) in cases.entries) {
        port.emit(CardError(key));
        await tester.pump();
        await tester.pump();
        expect(find.text(value), findsOneWidget);
        expect(find.textContaining('companionText'), findsNothing);
      }
      await _tap(tester, companionDismissKey);
      await tester.pump();
      expect(port.calls, ['dismiss']);
      expect(find.text('Find a text'), findsOneWidget);
    });

    test('core outcomes map to failures', () {
      expect(
        CardFailure.fromOutcome(
          const TextIngestRefused(
            TextIngestStage.validating,
            TextRefusal.drmProtected,
          ),
        )?.kind,
        CardFailureKind.drm,
      );
      expect(
        CardFailure.fromOutcome(
          const TextIngestNoSpace(
            stage: TextIngestStage.checkingSpace,
            requiredBytes: 5,
            freeBytes: 2,
          ),
        )?.neededBytes,
        5,
      );
      expect(
        CardFailure.fromOutcome(
          const TextIngestCancelled(TextIngestStage.copying),
        ),
        isNull,
      );
    });

    testWidgets('a state change is announced once, progress ticks never', (
      tester,
    ) async {
      final said = <String>[];
      tester.binding.defaultBinaryMessenger
          .setMockDecodedMessageHandler<dynamic>(SystemChannels.accessibility, (
            message,
          ) async {
            if (message is Map && message['type'] == 'announce') {
              said.add((message['data'] as Map)['message'] as String);
            }
            return null;
          });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger
            .setMockDecodedMessageHandler<dynamic>(
              SystemChannels.accessibility,
              null,
            ),
      );
      final port = FakeCardPort();
      await _pump(tester, port);
      port.emit(const CardConverting(fraction: 0.1));
      await tester.pump();
      port.emit(const CardConverting(fraction: 0.5));
      await tester.pump();
      port.emit(const CardLinked(dracula));
      await tester.pump();
      expect(said, ['Preparing the text', 'Text linked to Dracula']);
    });
  });

  for (final (theme, dark) in [('dark', true), ('light', false)]) {
    group('goldens at 200% text on 320 pt, $theme', () {
      final states = <String, CompanionCardState>{
        'unlinked': const CardUnlinked(),
        'converting': const CardConverting(fraction: 0.4),
        'downloading': const CardDownloading(fraction: 0.6),
        'linked': const CardLinked(dracula),
        'missing': CardFileMissing(
          dracula,
          MissingFileAction.addFileAgain.label,
        ),
        'error': const CardError(
          CardFailure(
            CardFailureKind.noSpace,
            neededBytes: 3200000,
            availableBytes: 1100000,
          ),
        ),
      };
      for (final MapEntry(:key, :value) in states.entries) {
        testWidgets(key, tags: ['golden'], (tester) async {
          final handle = tester.ensureSemantics();
          await _pump(
            tester,
            FakeCardPort(value),
            dark: dark,
            textScale: 2,
            size: const Size(320, 900),
          );
          await tester.pump(const Duration(milliseconds: 100));
          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('goldens/card_${key}_$theme.png'),
          );
          handle.dispose();
        });
      }
    });
  }
}
