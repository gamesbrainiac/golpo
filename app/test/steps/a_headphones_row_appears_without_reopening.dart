import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/play_on_harness.dart';

/// Usage: a headphones row appears without reopening
Future<void> aHeadphonesRowAppearsWithoutReopening(WidgetTester tester) async {
  expect(find.text('Play on'), findsOneWidget);
  expectRow('Headphones', OutputKind.wiredHeadphones, current: false);
  expectRow('This phone', OutputKind.phoneSpeaker, current: true);
}
