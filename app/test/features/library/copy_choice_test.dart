@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/library_book_detail_screen.dart';
import 'package:golpo/features/library/copies/copies_text.dart';
import 'package:golpo/features/library/copies/copy_choice.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../support/copies_harness.dart';
import '../../support/library_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/search_a11y_harness.dart';
import '../../support/shell_harness.dart';
import '../../support/test_file_system.dart';
import '../book_detail/library_book_harness.dart';

int _chosen(WidgetTester tester) =>
    tester.widget<RadioGroup<int>>(find.byType(RadioGroup<int>)).groupValue!;

String _effect(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(copyChoiceEffectKey)).data!;

void main() {
  testWidgets('says what goes, how much that frees and that it is final', (
    tester,
  ) async {
    await seedBookTwice();
    await openCopyChoice(tester);
    expect(_effect(tester), contains('frees 2 MB.'));
    expect(_effect(tester), contains('This cannot be undone.'));
    await tester.tap(find.byKey(copyChoiceOptionKey(1)));
    await tester.pumpAndSettle();
    expect(_effect(tester), contains('frees 3 MB.'));
    await tester.tap(find.byKey(copyChoiceKeepAllKey));
    await tester.pumpAndSettle();
    expect(_effect(tester), startsWith('Nothing is removed'));
    expect(_effect(tester), isNot(contains('undone')));
  });

  testWidgets('Cancel changes nothing and asks again', (tester) async {
    await seedBookTwice();
    await openCopyChoice(tester);
    await tester.tap(find.byKey(copyChoiceCancelKey));
    await tester.pumpAndSettle();
    expect(testFileSystem.deleted, isEmpty);
    expect((await storedTwice()).files, hasLength(2));
    expect(find.textContaining('2 copies'), findsOneWidget);
  });

  testWidgets('linked files: the text says that they stay', (tester) async {
    await seedBookTwice(linked: true);
    await openCopyChoice(tester);
    expect(_effect(tester), contains('The files stay in your folder.'));
    expect(_effect(tester), isNot(contains('deleted')));
    expect(_effect(tester), isNot(contains('frees')));
  });

  testWidgets('a missing file is said and nothing goes', (tester) async {
    final book = await seedBookTwice();
    testFileSystem.files.remove(twicePath(book, 'a.m4b'));
    await openCopyChoice(tester);
    await confirmCopyChoice(tester, copyChoiceOptionKey(0));
    expect(
      find.text(CopiesText.refused(KeepCopyRefusal.keptFileMissing)),
      findsOneWidget,
    );
    expect(testFileSystem.files, contains(twicePath(book, 'b.m4b')));
  });

  testWidgets('a book that arrives while the app is open is noticed', (
    tester,
  ) async {
    await testLibrary.addBook('Emma');
    await pumpGolpoApp(tester);
    expect(find.textContaining('2 copies'), findsNothing);
    await seedBookTwice();
    await tester.pumpAndSettle();
    expect(find.textContaining('2 copies'), findsOneWidget);
  });

  testWidgets('the page of the book has the notice; the action stays after '
      'Keep both', (tester) async {
    final book = await seedBookTwice();
    await openLibraryBook(tester, book);
    expect(find.byKey(libraryBookCopiesNoticeKey), findsOneWidget);
    final action = find.byKey(libraryBookChooseCopyKey);
    await tester.ensureVisible(action);
    await tester.pumpAndSettle();
    await tester.tap(action);
    await tester.pumpAndSettle();
    await confirmCopyChoice(tester, copyChoiceKeepAllKey);
    // The page is a lazy list: look from its top.
    await tester.drag(find.byType(Scrollable).last, const Offset(0, 2000));
    await tester.pumpAndSettle();
    expect(find.text('Frank Herbert'), findsOneWidget);
    expect(find.byKey(libraryBookCopiesNoticeKey), findsNothing);
    expect(action, findsOneWidget);
    await tester.ensureVisible(action);
    await tester.pumpAndSettle();
    await tester.tap(action);
    await tester.pumpAndSettle();
    await confirmCopyChoice(tester, copyChoiceOptionKey(1));
    expect((await storedTwice()).files.single.relativePath, 'b.m4b');
    await tester.drag(find.byType(Scrollable).last, const Offset(0, 2000));
    await tester.pumpAndSettle();
    expect(find.text('Frank Herbert'), findsOneWidget);
    expect(action, findsNothing);
  });

  testWidgets('works with the keyboard alone', (tester) async {
    await seedBookTwice();
    await openCopyChoice(tester);
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    bool on(Key key) {
      final focus = FocusManager.instance.primaryFocus?.context;
      if (focus == null) return false;
      var found = focus.widget.key == key;
      focus.visitAncestorElements((e) {
        found = found || e.widget.key == key;
        return !found;
      });
      return found;
    }

    expect(on(copyChoiceCancelKey), isTrue, reason: 'the safe action first');
    var tabs = 0;
    while (!on(copyChoiceOptionKey(0)) && tabs++ < 6) {
      await press(LogicalKeyboardKey.tab);
    }
    expect(on(copyChoiceOptionKey(0)), isTrue);
    await press(LogicalKeyboardKey.arrowDown);
    expect(_chosen(tester), 1);
    tabs = 0;
    while (!on(copyChoiceConfirmKey) && tabs++ < 6) {
      await press(LogicalKeyboardKey.tab);
    }
    expect(on(copyChoiceConfirmKey), isTrue);
    await press(LogicalKeyboardKey.enter);
    expect(find.byKey(copyChoiceKey), findsNothing);
    expect((await storedTwice()).files.single.relativePath, 'b.m4b');
  });

  testWidgets('a screen reader hears the notice, the facts in words and the '
      'choice', (tester) async {
    await seedBookTwice();
    await pumpGolpoApp(tester);
    ensureScreenReader(tester);
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel(RegExp('Dune.*Same audiobook twice', dotAll: true)),
      findsWidgets,
    );
    await openCopyChoice(tester);
    final first = tester.getSemantics(find.byKey(copyChoiceOptionKey(0)));
    expect(first.label, contains('First copy'));
    expect(first.label, contains('M4B, 3 megabytes, 53 minutes'));
    expect(first.label, contains('Suggested'));
    expect(
      first,
      isSemantics(
        hasCheckedState: true,
        isChecked: true,
        isInMutuallyExclusiveGroup: true,
        hasTapAction: true,
      ),
    );
    final effect = tester.getSemantics(find.byKey(copyChoiceEffectKey));
    expect(effect.label, contains('frees 2 megabytes'));
    expect(effect, isSemantics(isLiveRegion: true));
    releaseScreenReader();
  });

  for (final dark in [false, true]) {
    testWidgets('fits 320 points at 200 % text on a low screen (dark $dark)', (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = dark
          ? Brightness.dark
          : Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      useNarrowPhone(tester, height: 480);
      await seedBookTwice();
      await openCopyChoice(tester);
      expect(tester.takeException(), isNull);
      ensureScreenReader(tester);
      await tester.pumpAndSettle();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await confirmCopyChoice(tester, copyChoiceOptionKey(0));
      expect(tester.takeException(), isNull);
      expect((await storedTwice()).files, hasLength(1));
      releaseScreenReader();
    });
  }
}
