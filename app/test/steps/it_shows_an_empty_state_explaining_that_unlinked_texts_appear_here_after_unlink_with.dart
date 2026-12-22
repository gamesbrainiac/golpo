import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/unlinked_texts_screen.dart';

/// Usage: it shows an empty state explaining that unlinked texts appear here after Unlink with {'Keep file'}
Future<void>
itShowsAnEmptyStateExplainingThatUnlinkedTextsAppearHereAfterUnlinkWith(
  WidgetTester tester,
  String param1,
) async {
  expect(find.byKey(unlinkedTextsEmptyKey), findsOneWidget);
  expect(find.textContaining('"$param1"'), findsOneWidget);
}
