import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/play_on_harness.dart';

/// Usage: Golpo lists the Cast speaker as its own row
Future<void> golpoListsTheCastSpeakerAsItsOwnRow(WidgetTester tester) async {
  expectRow('Kitchen', OutputKind.cast, current: false);
  expect(playOnRow('remote:kitchen'), findsOneWidget);
}
