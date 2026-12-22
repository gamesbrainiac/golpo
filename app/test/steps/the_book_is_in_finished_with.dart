import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_screen.dart';

/// Usage: the book is in Finished with {'Added to library'}
Future<void> theBookIsInFinishedWith(WidgetTester tester, String param1) async {
  expect(find.byKey(downloadSectionKey('Finished')), findsOneWidget);
  expect(find.text('Dracula'), findsOneWidget);
  expect(find.text(param1), findsWidgets);
}
