import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_sample_control.dart';

/// Usage: the sample control shows {'Sample unavailable'}
///
/// "The rest of the screen" is checked by the next step.
Future<void> theSampleControlShows(WidgetTester tester, String param1) async {
  expect(
    find.descendant(
      of: find.byKey(pluginSampleControlKey),
      matching: find.text(param1),
    ),
    findsOneWidget,
  );
}
