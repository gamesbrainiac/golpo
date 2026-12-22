import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the acquisition history of {'Mock Store'} holds a completed credit acquisition of {'Dracula'} on {5} March
///
/// Adds one completed record (1 credit) to the scenario's history, dated
/// [day] March of the scenario year.
Future<void> theAcquisitionHistoryOfHoldsACompletedCreditAcquisitionOfOnMarch(
  WidgetTester tester,
  String param1,
  String param2,
  num param3,
) async {
  final plugin = pluginScenario.plugin(param1);
  pluginScenario.acquisitionHistory.add(
    AcquisitionAttempt(
      id: 'record-${pluginScenario.acquisitionHistory.length + 1}',
      pluginId: plugin.id,
      pluginName: plugin.name,
      sourceId: 'dracula',
      title: param2,
      method: 'credit',
      creditCost: 1,
      outcome: AcquisitionOutcome.completed,
      startedAt: DateTime(scenarioNow.year, 3, param3.toInt(), 12),
      finishedAt: DateTime(scenarioNow.year, 3, param3.toInt(), 12),
    ),
  );
}
