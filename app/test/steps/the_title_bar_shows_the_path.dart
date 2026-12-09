import 'package:flutter_test/flutter_test.dart';

/// Usage: the title bar shows the path {'Sci-fi'}
///
/// The folder screen's heading is the path from the top, names joined by " / ".
Future<void> theTitleBarShowsThePath(WidgetTester tester, String param1) async {
  expect(find.text(param1), findsOneWidget);
}
