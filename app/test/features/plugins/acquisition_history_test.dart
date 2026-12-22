// The acquisition history section of the plugin detail screen (task 2.12 of
// add-search-and-downloads; spec "Acquisition audit record"). One sentence per
// record, newest first, at most 20 listed; hidden when the plugin has no
// records.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart' show Scrollable;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_acquisition_history.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart'
    show detailListKey;
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart'
    show pluginDetailLocation;
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../../support/plugin_ui_harness.dart';
import '../../support/search_a11y_harness.dart';
import '../../support/search_harness.dart';

AcquisitionAttempt _record(
  String id, {
  String plugin = 'Mock Store',
  String title = 'Dracula',
  DateTime? at,
  int credits = 1,
  AcquisitionOutcome outcome = AcquisitionOutcome.completed,
  String? errorCode,
}) {
  final p = pluginScenario.plugin(plugin);
  final when = at ?? DateTime(scenarioNow.year, 3, 5, 12);
  return AcquisitionAttempt(
    id: id,
    pluginId: p.id,
    pluginName: p.name,
    sourceId: 'item-$id',
    title: title,
    method: 'credit',
    creditCost: credits,
    outcome: outcome,
    errorCode: errorCode,
    startedAt: when,
    finishedAt: when,
  );
}

Future<void> _openDetail(WidgetTester tester, [String name = 'Mock Store']) =>
    openPluginScreen(
      tester,
      pluginDetailLocation(pluginScenario.plugin(name).id),
    );

Finder _rowOf(String id) => find.byKey(acquisitionRecordKey(id));

/// The detail list is lazy: scroll until [target] is built.
Future<void> _reveal(WidgetTester tester, Finder target) =>
    tester.scrollUntilVisible(
      target,
      200,
      scrollable: find.descendant(
        of: find.byKey(detailListKey),
        matching: find.byType(Scrollable),
      ),
    );

void main() {
  testWidgets('a plugin with no records shows no history section', (
    tester,
  ) async {
    addSearchPlugin('Mock Store');
    await _openDetail(tester);
    expect(find.byKey(acquisitionHistoryKey), findsNothing);
    expect(find.text(acquisitionHeading), findsNothing);
  });

  testWidgets('records are listed newest first, one sentence each', (
    tester,
  ) async {
    addSearchPlugin('Mock Store');
    pluginScenario.acquisitionHistory.addAll([
      _record('old', title: 'Emma', at: DateTime(scenarioNow.year, 1, 9, 12)),
      _record(
        'new',
        title: 'Dracula',
        at: DateTime(scenarioNow.year, 6, 2, 12),
      ),
    ]);
    await _openDetail(tester);
    await _reveal(tester, _rowOf('old'));
    expect(find.text(acquisitionHeading), findsOneWidget);
    final newest = tester.getTopLeft(_rowOf('new')).dy;
    final oldest = tester.getTopLeft(_rowOf('old')).dy;
    expect(newest, lessThan(oldest));
    expect(
      find.descendant(
        of: _rowOf('new'),
        matching: find.text('2 June, Dracula, 1 credit, completed'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('each record is a single node that reads its sentence', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    addSearchPlugin('Mock Store');
    pluginScenario.acquisitionHistory.add(_record('a', credits: 0));
    await _openDetail(tester);
    await _reveal(tester, _rowOf('a'));
    final node = tester.getSemantics(_rowOf('a'));
    expect(node.label, '5 March, Dracula, free, completed');
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
    handle.dispose();
  });

  testWidgets('failed and unknown records name the stored error code', (
    tester,
  ) async {
    addSearchPlugin('Mock Store');
    pluginScenario.acquisitionHistory.addAll([
      _record(
        'f',
        title: 'Emma',
        outcome: AcquisitionOutcome.failed,
        errorCode: 'not-entitled',
      ),
      _record('p', title: 'Ivanhoe', outcome: AcquisitionOutcome.pending),
    ]);
    await _openDetail(tester);
    await _reveal(tester, _rowOf('p'));
    expect(
      find.text('5 March, Emma, 1 credit, failed, error not-entitled'),
      findsOneWidget,
    );
    expect(find.text('5 March, Ivanhoe, 1 credit, pending'), findsOneWidget);
  });

  testWidgets('plugin text is shown as plain text, not markup', (tester) async {
    addSearchPlugin('Mock Store');
    pluginScenario.acquisitionHistory.add(
      _record('m', title: '<b>Dracula</b> *now*'),
    );
    await _openDetail(tester);
    await _reveal(tester, _rowOf('m'));
    expect(
      find.text('5 March, <b>Dracula</b> *now*, 1 credit, completed'),
      findsOneWidget,
    );
  });

  testWidgets('a long title is cut and ends with an ellipsis', (tester) async {
    addSearchPlugin('Mock Store');
    final long = 'x' * (AcquisitionHistoryLimits.maxShownTitleChars + 50);
    pluginScenario.acquisitionHistory.add(_record('l', title: long));
    await _openDetail(tester);
    await _reveal(tester, _rowOf('l'));
    final shown = acquisitionRecordSentence(
      pluginScenario.acquisitionHistory.single,
      scenarioNow,
    );
    expect(shown, contains('\u2026, 1 credit'));
    expect(shown.length, lessThan(long.length));
    expect(find.text(shown), findsOneWidget);
  });

  testWidgets('only the 20 most recent records are listed, with a count', (
    tester,
  ) async {
    addSearchPlugin('Mock Store');
    const total = AcquisitionHistoryLimits.maxListedRecords + 5;
    pluginScenario.acquisitionHistory.addAll([
      for (var i = 0; i < total; i++)
        _record('r$i', at: DateTime(scenarioNow.year, 1, 1 + i, 12)),
    ]);
    await _openDetail(tester);
    await _reveal(tester, find.byKey(acquisitionHistoryMoreKey));
    expect(find.byKey(acquisitionRecordKey('r$total')), findsNothing);
    expect(find.byKey(acquisitionRecordKey('r${total - 1}')), findsOneWidget);
    expect(
      find.text(
        acquisitionMoreText(AcquisitionHistoryLimits.maxListedRecords, total),
      ),
      findsOneWidget,
    );
  });

  testWidgets('records of another plugin are not listed', (tester) async {
    addSearchPlugin('Mock Store');
    addSearchPlugin('Quiet Search');
    pluginScenario.acquisitionHistory.add(
      _record('q', plugin: 'Quiet Search', title: 'Persuasion'),
    );
    await _openDetail(tester);
    expect(find.byKey(acquisitionHistoryKey), findsNothing);
  });

  testWidgets('at 200% text on a 320 pt screen the records fit', (
    tester,
  ) async {
    useNarrowPhone(tester);
    addSearchPlugin('Mock Store');
    pluginScenario.acquisitionHistory.add(
      _record(
        'w',
        title: 'A very long title that has to wrap over several lines',
        outcome: AcquisitionOutcome.failed,
        errorCode: 'not-entitled',
      ),
    );
    await _openDetail(tester);
    await _reveal(tester, find.byKey(acquisitionHistoryKey));
    expect(find.byKey(acquisitionHistoryKey), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
