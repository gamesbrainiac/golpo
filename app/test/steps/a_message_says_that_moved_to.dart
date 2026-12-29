import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/organize/organize_text.dart';

/// Usage: a message says that {'Dune'} moved to {'Sci-fi'}
Future<void> aMessageSaysThatMovedTo(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  expect(find.text(movedToFolderText(param1, param2)), findsOneWidget);
}
