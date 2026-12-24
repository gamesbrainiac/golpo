import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_secret_row.dart';
import 'package:material_ui/material_ui.dart';

import '../support/secret_settings_harness.dart';

/// Usage: the key field is empty and masked
Future<void> theKeyFieldIsEmptyAndMasked(WidgetTester tester) async {
  final field = tester.widget<TextField>(find.byKey(secretFieldKey));
  expect(field.controller!.text, isEmpty);
  expect(field.obscureText, isTrue);
  expect(field.autocorrect, isFalse);
  expect(field.enableSuggestions, isFalse);
  expect(field.enableIMEPersonalizedLearning, isFalse);
  expect(field.autofillHints, isNull);
  expect(field.keyboardType, TextInputType.visiblePassword);
  await expectNoTypedValueAnywhere(tester);
}
