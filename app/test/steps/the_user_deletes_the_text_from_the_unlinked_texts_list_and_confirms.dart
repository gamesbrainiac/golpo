import 'package:flutter/widgets.dart' show ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/unlinked_texts_screen.dart';

import '../support/unlinked_texts_harness.dart';

/// Usage: the user deletes the text {'Dracula'} from the Unlinked texts list and confirms
Future<void> theUserDeletesTheTextFromTheUnlinkedTextsListAndConfirms(
  WidgetTester tester,
  String param1,
) async {
  final text = unlinkedTextTitled(param1);
  await tester.tap(find.byKey(ValueKey('unlinked-delete-${text.id}')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(unlinkedTextsDeleteConfirmKey));
  await tester.pumpAndSettle();
}
