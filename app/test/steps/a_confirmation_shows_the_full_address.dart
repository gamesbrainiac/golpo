import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/external_link_sheet.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: a confirmation shows the full address {'https://example.org/page'}
Future<void> aConfirmationShowsTheFullAddress(
  WidgetTester tester,
  String param1,
) async {
  final shown = tester.widget<SelectableText>(
    find.byKey(externalLinkAddressKey),
  );
  expect(shown.data, param1);
}
