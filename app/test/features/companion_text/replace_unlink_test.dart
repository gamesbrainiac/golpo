// The replace confirmation, the Unlink dialog and the "different file"
// question (task TXT-121 of add-companion-texts): each action against a fake
// card port, one end-to-end case per dialog on the real composition, the
// player tab watcher at its seam, and goldens in dark and light. Regenerate
// the goldens from `app/` with:
//   fvm flutter test --update-goldens test/features/companion_text/replace_unlink_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';
import 'package:golpo/features/companion_text/companion_text_confirmations.dart';
import 'package:golpo/features/companion_text/unlinked/unlinked_texts_port.dart'
    show UnlinkedOutcome;
import 'package:golpo/features/player/text/companion_link_watcher.dart';
import 'package:golpo/platform/text_picker/text_file_picker.dart';
import 'package:golpo/shell/root_navigator.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/companion_text_wiring_rig.dart';
import '../../support/replace_unlink_harness.dart';
import '../../theme/font_loader.dart';
import 'fake_card_port.dart';

const _picked = PickedTextFile(
  name: 'Dracula (revised).epub',
  sizeBytes: 2000000,
  path: '/cache/Dracula.epub',
);

/// A host app whose root navigator key serves [DialogCompanionTextConfirmations]
/// and whose page holds [home].
Future<GlobalKey<NavigatorState>> _pumpHost(
  WidgetTester tester, {
  Widget home = const Scaffold(body: Text('page')),
  bool dark = true,
  double textScale = 1,
  Size size = const Size(390, 844),
  ProviderContainer? container,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final key =
      container?.read(rootNavigatorKeyProvider) ?? GlobalKey<NavigatorState>();
  final app = MaterialApp(
    navigatorKey: key,
    theme: dark ? GolpoTheme.dark() : GolpoTheme.light(),
    debugShowCheckedModeBanner: false,
    builder: (context, page) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: page!,
    ),
    home: home,
  );
  await tester.pumpWidget(
    container == null
        ? ProviderScope(overrides: overrides, child: app)
        : UncontrolledProviderScope(container: container, child: app),
  );
  return key;
}

void main() {
  setUpAll(loadGolpoFonts);

  group('replace confirmation', () {
    Future<(Future<bool>, GlobalKey<NavigatorState>)> ask(
      WidgetTester tester, {
      String title = 'Dracula',
      bool dark = true,
      double textScale = 1,
      Size size = const Size(390, 844),
    }) async {
      final key = await _pumpHost(
        tester,
        dark: dark,
        textScale: textScale,
        size: size,
      );
      final answer = DialogCompanionTextConfirmations(key)
          .replace(textLink(title), _picked);
      await tester.pumpAndSettle();
      return (answer, key);
    }

    testWidgets('names both texts with format and size and says what is '
        'kept and what is discarded', (tester) async {
      await ask(tester);
      expect(find.byKey(companionReplaceDialogKey), findsOneWidget);
      expect(find.text('Replace the text?'), findsOneWidget);
      expect(find.text('Now linked: "Dracula" (EPUB, 1.1 MB)'), findsOneWidget);
      expect(
        find.text('New: "Dracula (revised).epub" (EPUB, 2 MB)'),
        findsOneWidget,
      );
      expect(find.textContaining('stays on this device'), findsOneWidget);
      expect(find.textContaining('Unlinked texts'), findsOneWidget);
      expect(
        find.textContaining(
          'reading position, chapter matches and corrections',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('cannot be brought back'), findsOneWidget);
    });

    testWidgets('Cancel has focus and answers no', (tester) async {
      final (answer, _) = await ask(tester);
      final cancel = tester.widget<TextButton>(
        find.byKey(companionReplaceCancelKey),
      );
      expect(cancel.autofocus, isTrue);
      await tester.tap(find.byKey(companionReplaceCancelKey));
      await tester.pumpAndSettle();
      expect(await answer, isFalse);
      expect(find.byKey(companionReplaceDialogKey), findsNothing);
    });

    testWidgets('dismissing the dialog is Cancel', (tester) async {
      final (answer, _) = await ask(tester);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(await answer, isFalse);
    });

    testWidgets('Replace answers yes, and a double tap pops only once', (
      tester,
    ) async {
      final (answer, _) = await ask(tester);
      await tester.tap(find.byKey(companionReplaceConfirmKey));
      await tester.tap(
        find.byKey(companionReplaceConfirmKey),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(await answer, isTrue);
      expect(
        find.text('page'),
        findsOneWidget,
        reason: 'the page is still there',
      );
    });

    testWidgets('a long title is cut in the middle, both ends stay', (
      tester,
    ) async {
      final title = 'Start of a very long title ${'x' * 120} the very end';
      await ask(tester, title: title);
      final shown = tester
          .widgetList<Text>(find.textContaining('Now linked'))
          .single
          .data!;
      expect(shown, contains('Start of a very'));
      expect(shown, contains('the very end'));
      expect(shown, contains('…'));
      expect(shown.length, lessThan(100));
    });

    testWidgets('the destructive action is styled as such', (tester) async {
      await ask(tester);
      final button = tester.widget<FilledButton>(
        find.byKey(companionReplaceConfirmKey),
      );
      final background = button.style!.backgroundColor!.resolve({});
      expect(background, GolpoTheme.dark().colorScheme.error);
    });
  });

  group('different file question', () {
    testWidgets('says the file is not the earlier one; Cancel is default', (
      tester,
    ) async {
      final key = await _pumpHost(tester);
      final answer = DialogCompanionTextConfirmations(key)
          .differentFile(textLink('Dracula'));
      await tester.pumpAndSettle();
      expect(find.text('Use a different file?'), findsOneWidget);
      expect(
        find.textContaining('not the one that was linked'),
        findsOneWidget,
      );
      expect(find.textContaining('may not fit'), findsOneWidget);
      expect(
        tester
            .widget<TextButton>(find.byKey(companionDifferentFileCancelKey))
            .autofocus,
        isTrue,
      );
      await tester.tap(find.byKey(companionDifferentFileConfirmKey));
      await tester.pumpAndSettle();
      expect(await answer, isTrue);
    });

    testWidgets('Cancel answers no', (tester) async {
      final key = await _pumpHost(tester);
      final answer = DialogCompanionTextConfirmations(key)
          .differentFile(textLink('Dracula'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(companionDifferentFileCancelKey));
      await tester.pumpAndSettle();
      expect(await answer, isFalse);
    });
  });

  group('unlink dialog', () {
    Future<FakeCardPort> open(WidgetTester tester) async {
      final port = FakeCardPort(const CardLinked(dracula));
      await _pumpHost(
        tester,
        home: const Scaffold(
          body: SingleChildScrollView(child: CompanionTextCard(bookId: 'b1')),
        ),
        overrides: [companionTextCardPortProvider.overrideWithValue(port)],
      );
      await tester.pump();
      await tester.tap(find.byKey(companionUnlinkKey));
      await tester.pumpAndSettle();
      return port;
    }

    testWidgets('explains each action in one line', (tester) async {
      await open(tester);
      expect(find.text('Unlink "Dracula"?'), findsOneWidget);
      expect(find.textContaining('Keep file: the text stays'), findsOneWidget);
      expect(
        find.textContaining('Settings > Storage > Unlinked texts'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Delete file: the file and everything'),
        findsOneWidget,
      );
      expect(find.textContaining('This cannot be undone'), findsOneWidget);
      for (final key in [
        companionUnlinkCancelKey,
        companionUnlinkKeepKey,
        companionUnlinkDeleteKey,
      ]) {
        expect(
          tester.getSize(find.byKey(key)).height,
          greaterThanOrEqualTo(44),
        );
      }
    });

    testWidgets('Delete file asks for nothing further and unlinks once', (
      tester,
    ) async {
      final port = await open(tester);
      await tester.tap(find.byKey(companionUnlinkDeleteKey));
      await tester.tap(
        find.byKey(companionUnlinkDeleteKey),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(port.calls, ['unlink:deleteFile']);
      expect(find.byKey(companionUnlinkDialogKey), findsNothing);
    });

    testWidgets('Keep file unlinks with keepFile', (tester) async {
      final port = await open(tester);
      await tester.tap(find.byKey(companionUnlinkKeepKey));
      await tester.pumpAndSettle();
      expect(port.calls, ['unlink:keepFile']);
    });

    testWidgets('dismissing the dialog is Cancel and focus returns to Unlink', (
      tester,
    ) async {
      final port = await open(tester);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(port.calls, isEmpty);
      final focused = tester.binding.focusManager.primaryFocus?.context;
      expect(focused, isNotNull);
      var onUnlink = false;
      focused!.visitAncestorElements((e) {
        if (e.widget.key == companionUnlinkKey) onUnlink = true;
        return !onUnlink;
      });
      expect(onUnlink, isTrue, reason: 'the Unlink action has focus again');
    });

    testWidgets('the card announces the result once', (tester) async {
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
      await open(tester);
      await tester.tap(find.byKey(companionUnlinkKeepKey));
      await tester.pumpAndSettle();
      expect(
        said.where((m) => m == CompanionCardText.unlinkedKept),
        hasLength(1),
      );
    });
  });

  group('the card updates from the service on the real composition', () {
    late CompanionWiringRig rig;

    Future<void> openCard(WidgetTester tester, String bookId) async {
      await _pumpHost(
        tester,
        container: rig.container,
        home: Scaffold(
          body: SingleChildScrollView(child: CompanionTextCard(bookId: bookId)),
        ),
      );
      // The app's root navigator key is the one the real dialogs use.
      await tester.pump();
    }

    Future<void> withRig(
      WidgetTester tester,
      Future<void> Function(String bookId) body,
    ) async {
      rig = (await tester.runAsync(CompanionWiringRig.start))!;
      try {
        await tester.runAsync(() => rig.launch(realConfirmations: true));
        final bookId = (await tester.runAsync(
          () => rig.addBook('Wiring Test Book'),
        ))!;
        await tester.runAsync(() => addThroughCard(rig, bookId));
        await body(bookId);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(rig.close);
      }
    }

    Future<void> insertPosition(String bookId) async {
      final db = await rig.database;
      await db
          .into(db.textReadingPositions)
          .insert(
            TextReadingPositionsCompanion.insert(
              bookId: bookId,
              textChapter: 1,
              blockIndex: 7,
              charOffset: const Value(3),
              updatedAt: DateTime.utc(2026, 12, 22),
            ),
          );
    }

    Future<int?> positionBlock(String bookId) async {
      final db = await rig.database;
      return (await (db.select(
        db.textReadingPositions,
      )..where((t) => t.bookId.equals(bookId))).getSingleOrNull())?.blockIndex;
    }

    testWidgets('Keep file: the text is in Unlinked texts and linking it '
        'again restores the reading position', (tester) async {
      await withRig(tester, (bookId) async {
        await tester.runAsync(() => insertPosition(bookId));
        await openCard(tester, bookId);
        await settleReal(
          tester,
          () => find.byKey(companionUnlinkKey).evaluate().isNotEmpty,
        );
        await tester.tap(find.byKey(companionUnlinkKey));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(companionUnlinkKeepKey));
        await settleReal(
          tester,
          () => find.byKey(companionAddFileKey).evaluate().isNotEmpty,
        );
        expect(find.byKey(companionAddFileKey), findsOneWidget);
        final list = (await tester.runAsync(
          () => rig.composition.service.unlinkedTexts(),
        ))!;
        expect(list.single.title, wiringEpubTitle);
        expect(
          await tester.runAsync(
            () => rig.unlinked.link(list.single.id, bookId),
          ),
          UnlinkedOutcome.done,
        );
        expect(await tester.runAsync(() => positionBlock(bookId)), 7);
      });
    });

    testWidgets('Delete file: the text and its folder are gone', (
      tester,
    ) async {
      await withRig(tester, (bookId) async {
        await openCard(tester, bookId);
        await settleReal(
          tester,
          () => find.byKey(companionUnlinkKey).evaluate().isNotEmpty,
        );
        await tester.tap(find.byKey(companionUnlinkKey));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(companionUnlinkDeleteKey));
        await settleReal(
          tester,
          () => find.byKey(companionAddFileKey).evaluate().isNotEmpty,
        );
        expect(find.byKey(companionAddFileKey), findsOneWidget);
        // The service commits the unlink, then deletes the folder: the card
        // can be ahead of the disk for a moment.
        await settleReal(tester, () => rig.textFolders().isEmpty);
        expect(rig.textFolders(), isEmpty);
        expect(
          await tester.runAsync(() => rig.composition.service.unlinkedTexts()),
          isEmpty,
        );
      });
    });

    testWidgets('Cancel on the Unlink dialog changes nothing', (tester) async {
      await withRig(tester, (bookId) async {
        await openCard(tester, bookId);
        await settleReal(
          tester,
          () => find.byKey(companionUnlinkKey).evaluate().isNotEmpty,
        );
        await tester.tap(find.byKey(companionUnlinkKey));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(companionUnlinkCancelKey));
        await tester.pumpAndSettle();
        expect(find.byKey(companionUnlinkKey), findsOneWidget);
        expect(rig.textFolders(), hasLength(1));
      });
    });

    testWidgets('Replace: the new text is linked, the old one is an unlinked '
        'text and what was remembered for it is gone', (tester) async {
      await withRig(tester, (bookId) async {
        await tester.runAsync(() => insertPosition(bookId));
        final old = (await tester.runAsync(
          () => rig.composition.service.linkOf(bookId),
        ))!;
        await openCard(tester, bookId);
        await settleReal(
          tester,
          () => find.byKey(companionChangeKey).evaluate().isNotEmpty,
        );
        await tester.runAsync(() => rig.pickNext('Second.epub', wiringEpub()));
        await tester.tap(find.byKey(companionChangeKey));
        await settleReal(
          tester,
          () => find.byKey(companionReplaceDialogKey).evaluate().isNotEmpty,
        );
        expect(find.byKey(companionReplaceDialogKey), findsOneWidget);
        expect(find.textContaining('Second.epub'), findsOneWidget);
        await tester.tap(find.byKey(companionReplaceConfirmKey));
        // The conversion needs the card's pumps: no database access from
        // here until the card is back to linked.
        await settleReal(tester, () => rig.textFolders().length == 2);
        await settleReal(
          tester,
          () =>
              find.text(CompanionCardText.converting).evaluate().isEmpty &&
              find.byKey(companionChangeKey).evaluate().isNotEmpty,
        );
        await untilReal(
          tester,
          () async =>
              (await rig.composition.service.unlinkedTexts()).isNotEmpty,
        );
        final list = (await tester.runAsync(
          () => rig.composition.service.unlinkedTexts(),
        ))!;
        expect(list.single.id, old.id);
        final now = await tester.runAsync(
          () => rig.composition.service.linkOf(bookId),
        );
        expect(now!.id, isNot(old.id));
        expect(await tester.runAsync(() => positionBlock(bookId)), isNull);
      });
    });

    testWidgets('Cancel on the replace confirmation changes nothing', (
      tester,
    ) async {
      await withRig(tester, (bookId) async {
        await openCard(tester, bookId);
        await settleReal(
          tester,
          () => find.byKey(companionChangeKey).evaluate().isNotEmpty,
        );
        await tester.runAsync(() => rig.pickNext('Second.epub', wiringEpub()));
        await tester.tap(find.byKey(companionChangeKey));
        await settleReal(
          tester,
          () => find.byKey(companionReplaceDialogKey).evaluate().isNotEmpty,
        );
        await tester.tap(find.byKey(companionReplaceCancelKey));
        await tester.pumpAndSettle();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        expect(rig.textFolders(), hasLength(1));
        expect(
          await tester.runAsync(() => rig.composition.service.unlinkedTexts()),
          isEmpty,
        );
        expect(File(rig.picker.next!.path).existsSync(), isTrue);
      });
    });
  });

  group('the player returns to Cover when the link disappears', () {
    test('Text stays while linked and is Cover once unlinked', () async {
      final rig = playerTabRig();
      await rig.settle();
      expect(rig.switchVisible, isTrue);
      await rig.selectText();
      await rig.settle();
      expect(rig.tab, PlayerTab.text);

      rig.port.emit(const CardUnlinked());
      await rig.settle();
      expect(rig.tab, PlayerTab.cover);
      expect(rig.switchVisible, isFalse);
      expect(rig.store.values, isNot(contains('player.tab.b1')));
    });

    test(
      'the tab is Cover again after relinking (the reset is remembered)',
      () async {
        final rig = playerTabRig();
        await rig.selectText();
        await rig.settle();
        rig.port.emit(const CardUnlinked());
        await rig.settle();
        rig.port.emit(const CardLinked(dracula));
        await rig.settle();
        expect(rig.switchVisible, isTrue);
        expect(rig.tab, PlayerTab.cover);
      },
    );

    test(
      'a replace in progress keeps the Text tab; a missing file keeps it',
      () async {
        final rig = playerTabRig();
        await rig.selectText();
        await rig.settle();
        rig.port.emit(const CardConverting(fraction: 0.3));
        await rig.settle();
        expect(rig.tab, PlayerTab.text);
        rig.port.emit(const CardFileMissing(dracula, 'Add the file again'));
        await rig.settle();
        expect(rig.tab, PlayerTab.text);
      },
    );

    test('a stale Text tab of a book unlinked while closed is reset', () async {
      final rig = playerTabRig(const CardUnlinked());
      rig.store.values[PlayerTabStore.keyOf('b1')] = 'text';
      await rig.settle();
      expect(rig.tab, PlayerTab.cover);
      expect(rig.store.values, isNot(contains('player.tab.b1')));
    });
  });

  for (final (theme, dark) in [('dark', true), ('light', false)]) {
    group('goldens at 200% text on 320 pt, $theme', () {
      Future<void> shown(
        WidgetTester tester,
        String name,
        Future<void> Function(GlobalKey<NavigatorState> key) open, {
        List<Key> actions = const [],
      }) async {
        final handle = tester.ensureSemantics();
        final key = await _pumpHost(
          tester,
          dark: dark,
          textScale: 2,
          size: const Size(320, 900),
        );
        await open(key);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        // The actions stack: each starts below the previous one.
        for (var i = 1; i < actions.length; i++) {
          expect(
            tester.getTopLeft(find.byKey(actions[i])).dy,
            greaterThan(tester.getTopLeft(find.byKey(actions[i - 1])).dy),
          );
        }
        for (final a in actions) {
          expect(
            tester.getSize(find.byKey(a)).height,
            greaterThanOrEqualTo(44),
          );
        }
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/${name}_$theme.png'),
        );
        handle.dispose();
      }

      testWidgets('replace confirmation', tags: ['golden'], (tester) async {
        await shown(
          tester,
          'replace_dialog',
          (key) async {
            unawaited(
              DialogCompanionTextConfirmations(key)
                  .replace(textLink('Dracula'), _picked),
            );
          },
          actions: const [
            companionReplaceCancelKey,
            companionReplaceConfirmKey,
          ],
        );
      });

      testWidgets('unlink dialog', tags: ['golden'], (tester) async {
        await shown(
          tester,
          'unlink_dialog',
          (key) async {
            unawaited(
              showUnlinkDialog(
                key.currentContext!,
                title: 'Dracula',
                format: 'EPUB',
                sizeLabel: '1.1 MB',
              ),
            );
          },
          actions: const [
            companionUnlinkCancelKey,
            companionUnlinkKeepKey,
            companionUnlinkDeleteKey,
          ],
        );
      });
    });
  }
}
