// LIB-326: 10 points (not 2) between the round "+" and the edge where the
// books scroll away, in the library and in a folder, on a phone and a tablet.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_widgets.dart';
import 'package:golpo/features/library/library_list.dart';

import '../../support/library_harness.dart';
import '../../support/shell_harness.dart';

const _disc = 44.0;

void main() {
  for (final (name, size) in const [
    ('phone', Size(390, 844)),
    ('tablet', Size(1280, 800)),
  ]) {
    for (final folder in [false, true]) {
      testWidgets(
        '10 points under the "+" in the ${folder ? 'folder' : 'library'} on a $name',
        (tester) async {
          tester.view
            ..physicalSize = size
            ..devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final parent = await testLibrary.addFolder('Shelf');
          await testLibrary.addBooks(6, parentId: folder ? parent.id : null);
          await pumpGolpoApp(
            tester,
            location: folder ? '/library/folder/${parent.id}' : '/library',
          );
          await tester.pumpAndSettle();
          final list = find.byKey(
            folder ? libraryFolderListKey : libraryListKey,
          );
          expect(list, findsOneWidget);
          final discBottom =
              tester.getCenter(find.byKey(importAddButtonKey)).dy + _disc / 2;
          expect(tester.getTopLeft(list).dy - discBottom, 10);
        },
      );
    }
  }
}
