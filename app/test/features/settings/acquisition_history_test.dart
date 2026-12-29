// Settings > Acquisition history (add-search-and-downloads, task 2.16; spec
// book-acquisition "Acquisition audit record"). Every record of every plugin,
// newest first, grouped by plugin; records of a removed plugin stay listed
// under the stored name with "(removed)"; no internal field is rendered.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart'
    show ListView, Scrollable, Semantics, Text;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_acquisition_history.dart'
    show acquisitionRecordKey;
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart'
    show acquisitionHeading, acquisitionMoreText;
import 'package:golpo/features/settings/acquisition_history_screen.dart';
import 'package:golpo/features/settings/settings_screen.dart';
import 'package:golpo/shell/destinations.dart' show AppRoutes;
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart' show Brightness;

import '../../support/plugin_ui_harness.dart';
import '../../support/search_a11y_harness.dart' show useNarrowPhone;
import '../../support/search_harness.dart';
import '../../support/shell_harness.dart';

const _removedId = 'old-reader';

AcquisitionAttempt _rec(
  String id, {
  required String pluginId,
  String pluginName = 'Mock Store',
  String title = 'Dracula',
  DateTime? at,
  int credits = 1,
  AcquisitionOutcome outcome = AcquisitionOutcome.completed,
  String? errorCode,
  String? errorMessage,
  String? libraryBookId,
}) {
  final when = at ?? DateTime(scenarioNow.year, 3, 5, 12);
  return AcquisitionAttempt(
    id: id,
    pluginId: pluginId,
    pluginName: pluginName,
    sourceId: 'src-$id',
    title: title,
    method: 'credit',
    creditCost: credits,
    outcome: outcome,
    errorCode: errorCode,
    errorMessage: errorMessage,
    startedAt: when,
    finishedAt: when,
    libraryBookId: libraryBookId,
  );
}

/// Opens the app on [location] with [records] as the store's whole history,
/// over the scenario's installed plugins (a record whose plugin is not among
/// them is a removed plugin's).
Future<void> _open(
  WidgetTester tester,
  List<AcquisitionAttempt> records, {
  String location = acquisitionHistoryLocation,
}) => pumpGolpoApp(
  tester,
  location: location,
  overrides: [
    ...pluginScenario.overrides(),
    allAcquisitionRecordsProvider.overrideWith((ref) async => records),
  ],
);

Finder _rowOf(String id) => find.byKey(acquisitionRecordKey(id));

/// The screen's list is lazy: scroll until [target] is built.
Future<void> _reveal(WidgetTester tester, Finder target) => tester
    .scrollUntilVisible(target, 200, scrollable: find.byType(Scrollable).first);

void main() {
  testWidgets('every plugin is a group, removed plugins included', (
    tester,
  ) async {
    addSearchPlugin('Mock Store');
    addSearchPlugin('Quiet Search');
    await _open(tester, [
      _rec('a', pluginId: 'mock-store', title: 'Dracula'),
      _rec(
        'b',
        pluginId: 'quiet-search',
        pluginName: 'Quiet Search',
        title: 'Persuasion',
        at: DateTime(scenarioNow.year, 1, 9, 12),
      ),
      _rec(
        'c',
        pluginId: _removedId,
        pluginName: 'Old Reader',
        title: 'Emma',
        at: DateTime(scenarioNow.year, 2, 1, 12),
      ),
    ]);
    expect(find.text(acquisitionHeading), findsOneWidget);
    expect(find.text('Mock Store'), findsOneWidget);
    expect(find.text('Quiet Search'), findsOneWidget);
    expect(find.text('Old Reader (removed)'), findsOneWidget);
    expect(find.text('Quiet Search (removed)'), findsNothing);
    expect(find.text('2 June, Dracula, 1 credit, completed'), findsNothing);
    expect(find.text('5 March, Dracula, 1 credit, completed'), findsOneWidget);
    expect(find.text('1 February, Emma, 1 credit, completed'), findsOneWidget);
    expect(
      find.text('9 January, Persuasion, 1 credit, completed'),
      findsOneWidget,
    );
  });

  testWidgets('records are newest first, and groups follow their newest', (
    tester,
  ) async {
    addSearchPlugin('Mock Store');
    addSearchPlugin('Quiet Search');
    await _open(tester, [
      _rec(
        'old-quiet',
        pluginId: 'quiet-search',
        pluginName: 'Quiet Search',
        title: 'Persuasion',
        at: DateTime(scenarioNow.year, 1, 9, 12),
      ),
      _rec('new-mock', pluginId: 'mock-store', title: 'Dracula'),
      _rec(
        'new-quiet',
        pluginId: 'quiet-search',
        pluginName: 'Quiet Search',
        title: 'Emma',
        at: DateTime(scenarioNow.year, 6, 20, 12),
      ),
    ]);
    await _reveal(tester, _rowOf('old-quiet'));
    // Quiet Search's newest record (20 June) is above Mock Store's (5 March).
    final quietTop = tester.getTopLeft(_rowOf('new-quiet')).dy;
    final mockTop = tester.getTopLeft(_rowOf('new-mock')).dy;
    final oldQuietTop = tester.getTopLeft(_rowOf('old-quiet')).dy;
    expect(quietTop, lessThan(oldQuietTop));
    expect(quietTop, lessThan(mockTop));
    // Inside a group, the newer record comes first.
    expect(oldQuietTop, greaterThan(quietTop));
  });

  testWidgets('a removed plugin keeps its records under the stored name', (
    tester,
  ) async {
    await _open(tester, [
      _rec(
        'gone',
        pluginId: _removedId,
        pluginName: 'Old Reader',
        title: 'Ivanhoe',
        outcome: AcquisitionOutcome.failed,
        errorCode: 'not-entitled',
      ),
    ]);
    expect(find.text('Old Reader (removed)'), findsOneWidget);
    expect(
      find.text('5 March, Ivanhoe, 1 credit, failed, error not-entitled'),
      findsOneWidget,
    );
  });

  testWidgets('failed, pending and free attempts read as sentences', (
    tester,
  ) async {
    addSearchPlugin('Mock Store');
    await _open(tester, [
      _rec(
        'f',
        pluginId: 'mock-store',
        title: 'Emma',
        outcome: AcquisitionOutcome.failed,
        errorCode: 'rate-limited',
      ),
      _rec(
        'p',
        pluginId: 'mock-store',
        title: 'Ivanhoe',
        outcome: AcquisitionOutcome.pending,
      ),
      _rec('z', pluginId: 'mock-store', title: 'Sample', credits: 0),
      _rec(
        'u',
        pluginId: 'mock-store',
        title: 'Persuasion',
        outcome: AcquisitionOutcome.unknown,
        credits: 3,
      ),
    ]);
    expect(
      find.text('5 March, Emma, 1 credit, failed, error rate-limited'),
      findsOneWidget,
    );
    expect(find.text('5 March, Ivanhoe, 1 credit, pending'), findsOneWidget);
    expect(find.text('5 March, Sample, free, completed'), findsOneWidget);
    expect(
      find.text('5 March, Persuasion, 3 credits, result unknown'),
      findsOneWidget,
    );
  });

  testWidgets('an empty store shows the empty sentence and no rows', (
    tester,
  ) async {
    await _open(tester, const []);
    expect(find.byKey(acquisitionHistoryEmptyKey), findsOneWidget);
    expect(find.text(acquisitionHistoryEmptyText), findsOneWidget);
    expect(find.text(acquisitionHeading), findsOneWidget);
  });

  testWidgets('no internal field of a record is rendered', (tester) async {
    addSearchPlugin('Mock Store');
    await _open(tester, [
      _rec(
        'rec-secret-1',
        pluginId: 'org.secret.store',
        pluginName: 'Secret Store',
        title: 'Dracula',
        outcome: AcquisitionOutcome.failed,
        errorCode: 'not-entitled',
        errorMessage: 'token=tok-123 cookie=session-9',
        libraryBookId: 'lib-secret-9',
      ),
    ]);
    expect(find.text('Secret Store (removed)'), findsOneWidget);
    final texts = [
      for (final t in tester.widgetList<Text>(find.byType(Text))) t.data ?? '',
    ].join('\n');
    for (final secret in [
      'rec-secret-1',
      'org.secret.store',
      'src-rec-secret-1',
      'lib-secret-9',
      'tok-123',
      'session-9',
    ]) {
      expect(texts, isNot(contains(secret)), reason: secret);
    }
  });

  testWidgets('each row is one sentence, group headings are headings', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    addSearchPlugin('Mock Store');
    await _open(tester, [_rec('a', pluginId: 'mock-store', credits: 0)]);
    await _reveal(tester, _rowOf('a'));
    final row = tester.getSemantics(_rowOf('a'));
    expect(row.label, '5 March, Dracula, free, completed');
    expect(row.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
    final heading = tester.getSemantics(
      find.ancestor(
        of: find.text('Mock Store'),
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.header == true,
        ),
      ),
    );
    expect(heading.getSemanticsData().flagsCollection.isHeader, isTrue);
    handle.dispose();
  });

  testWidgets('a deep link opens the screen and its Back returns to Settings', (
    tester,
  ) async {
    await _open(tester, const []);
    expect(find.byKey(acquisitionHistoryBackKey), findsOneWidget);
    await tester.tap(find.byKey(acquisitionHistoryBackKey));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.byKey(acquisitionHistoryBackKey), findsNothing);
  });

  testWidgets('the Settings row opens the history', (tester) async {
    await _open(tester, const [], location: AppRoutes.settings);
    await tester.scrollUntilVisible(
      find.byKey(acquisitionHistoryRowKey),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(
      tester.element(find.byKey(acquisitionHistoryRowKey)),
      alignment: 0.2,
    );
    await tester.pump();
    await tester.tap(find.byKey(acquisitionHistoryRowKey));
    await tester.pumpAndSettle();
    expect(find.byKey(acquisitionHistoryEmptyKey), findsOneWidget);
  });

  testWidgets('more than the Settings limit shows the count', (tester) async {
    addSearchPlugin('Mock Store');
    const limit = AcquisitionHistoryLimits.maxListedInSettings;
    const total = limit + 3;
    await _open(tester, [
      for (var i = 0; i < total; i++)
        _rec(
          'r$i',
          pluginId: 'mock-store',
          at: DateTime(scenarioNow.year, 1, 1, 12).add(Duration(hours: i)),
        ),
    ]);
    await tester.scrollUntilVisible(
      find.byKey(acquisitionHistoryAllMoreKey),
      500,
      scrollable: find.descendant(
        of: find.bySubtype<ListView>(),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text(acquisitionMoreText(limit, total)), findsOneWidget);
  });

  testWidgets('at 200% text on a 320 pt screen the rows lay out', (
    tester,
  ) async {
    useNarrowPhone(tester);
    addSearchPlugin('Mock Store');
    await _open(tester, [
      _rec(
        'w',
        pluginId: 'mock-store',
        title: 'A very long title that has to wrap over several lines',
        outcome: AcquisitionOutcome.failed,
        errorCode: 'not-entitled',
      ),
      _rec(
        'x',
        pluginId: _removedId,
        pluginName: 'An Old Reader With A Long Name Too',
        title: 'Another very long title for the removed plugin group',
      ),
    ]);
    await _reveal(tester, _rowOf('x'));
    expect(_rowOf('x'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets('Acquisition history, ${brightness.name}', tags: ['golden'], (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addSearchPlugin('Mock Store');
      await _open(tester, [
        _rec('g1', pluginId: 'mock-store', title: 'Dracula'),
        _rec(
          'g2',
          pluginId: _removedId,
          pluginName: 'Old Reader',
          title: 'Emma',
          outcome: AcquisitionOutcome.failed,
          errorCode: 'not-entitled',
          at: DateTime(scenarioNow.year, 2, 1, 12),
        ),
      ]);
      await expectLater(
        find.byType(AcquisitionHistoryScreen),
        matchesGoldenFile('goldens/acquisition_history_${brightness.name}.png'),
      );
    });
  }
}
