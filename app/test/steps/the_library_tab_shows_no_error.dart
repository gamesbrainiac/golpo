import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_screen.dart';

/// Usage: the Library tab shows no error
Future<void> theLibraryTabShowsNoError(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  expect(find.byKey(libraryEmptyStateKey), findsOneWidget);
  expect(
    find.text('Add audiobooks from your device to start listening.'),
    findsOneWidget,
  );
  expect(find.textContaining('lugins could not'), findsNothing);
  expect(find.textContaining('not signed for release'), findsNothing);
}
