import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_account_card.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:material_ui/material_ui.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the account card shows the last known values labelled with when they were updated
Future<void>
theAccountCardShowsTheLastKnownValuesLabelledWithWhenTheyWereUpdated(
  WidgetTester tester,
) async {
  expectAccountCard(tester, name: 'Ada', credits: '120', owned: '7');
  expect(
    tester.widget<Text>(find.byKey(accountUpdatedKey)).data,
    lastUpdatedText(scenarioNow.subtract(lastKnownAge), scenarioNow),
  );
}
