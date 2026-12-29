import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/edit/book_editor_provider.dart';
import 'package:golpo/features/library/edit/edit_item_screen.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/delete_checks.dart';
import '../../support/library_harness.dart';
import '../../support/library_reveal.dart';
import '../../support/shell_harness.dart';

final class _FakePicker implements CoverImagePicker {
  _FakePicker(this.bytes);

  final Uint8List bytes;

  @override
  Future<Uint8List?> pickImage() async => bytes;
}

Future<void> _openEdit(WidgetTester tester, String title) async {
  await revealInLibrary(tester, find.byTooltip('Actions for $title'));
  await tester.tap(find.byTooltip('Actions for $title'));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(rowEditKey));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a new title and author are saved and shown in the list', (
    tester,
  ) async {
    await testLibrary.addBook('Dune');
    await pumpLibraryForDelete(tester);
    await _openEdit(tester, 'Dune');

    await tester.enterText(find.byKey(editTitleKey), 'Dune (1965)');
    await tester.enterText(find.byKey(editAuthorKey), 'Frank Herbert');
    await tester.tap(find.byKey(editSaveKey));
    await tester.pumpAndSettle();

    expect(find.byKey(editScreenKey), findsNothing);
    expect(find.text('Dune (1965)'), findsOneWidget);
    expect(find.textContaining('Frank Herbert'), findsOneWidget);
  });

  testWidgets('an unreadable image is explained and the screen stays', (
    tester,
  ) async {
    await testLibrary.addBook('Dune');
    await pumpGolpoApp(
      tester,
      overrides: [
        coverImagePickerProvider.overrideWithValue(
          _FakePicker(Uint8List.fromList([1, 2, 3])),
        ),
        coverEncoderProvider.overrideWithValue((b) async => null),
      ],
    );
    await _openEdit(tester, 'Dune');

    await tester.tap(find.byKey(editCoverChooseKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(editSaveKey));
    await tester.pumpAndSettle();

    expect(find.byKey(editScreenKey), findsOneWidget);
    expect(find.byKey(editMessageKey), findsOneWidget);
  });

  testWidgets('the form scrolls in landscape at 200% text', (tester) async {
    await testLibrary.addBook('Dune');
    await pumpLibraryForDelete(tester);
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    await _openEdit(tester, 'Dune');

    await tester.dragFrom(const Offset(400, 250), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(editCoverChooseKey), findsOneWidget);
  });
}
