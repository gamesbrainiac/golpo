import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/play_on_harness.dart';

/// Usage: the current row changes to headphones
Future<void> theCurrentRowChangesToHeadphones(WidgetTester tester) async {
  expectRow('Headphones', OutputKind.wiredHeadphones, current: true);
  expectRow('This phone', OutputKind.phoneSpeaker, current: false);
  expect(find.byKey(playOnCurrentKey), findsOneWidget);
}
