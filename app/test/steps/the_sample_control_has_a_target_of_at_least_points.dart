import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_sample_control.dart';

/// Usage: the sample control has a target of at least {44} points
Future<void> theSampleControlHasATargetOfAtLeastPoints(
  WidgetTester tester,
  num param1,
) async {
  final size = tester.getSize(find.byKey(pluginSampleButtonKey));
  expect(size.width, greaterThanOrEqualTo(param1));
  expect(size.height, greaterThanOrEqualTo(param1));
}
