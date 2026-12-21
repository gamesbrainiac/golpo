import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';

/// Usage: a loading state is shown for the details
Future<void> aLoadingStateIsShownForTheDetails(WidgetTester tester) async {
  expect(find.byKey(pluginBookLoadingKey), findsOneWidget);
}
