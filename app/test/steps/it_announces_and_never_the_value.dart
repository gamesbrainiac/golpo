import 'package:flutter_test/flutter_test.dart';

import '../support/secret_settings_harness.dart';

/// Usage: it announces {'TorBox API key, Set, button'} and never the value
Future<void> itAnnouncesAndNeverTheValue(
  WidgetTester tester,
  String param1,
) async {
  final node = secretFocus!;
  final spoken = [node.label, if (node.hint.isNotEmpty) node.hint].join(', ');
  expect('$spoken, button', param1);
  expect(node.getSemanticsData().flagsCollection.isButton, isTrue);
  await expectNoTypedValueAnywhere(tester);
}
