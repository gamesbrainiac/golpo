// The credit-balance alert and the suspended status with its reason on the
// plugin list and detail screens (task 6.18 of add-plugin-runtime). Regenerate
// the goldens from the `app/` directory with:
//   fvm flutter test --update-goldens test/features/plugins/credit_alert_test.dart
import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_account_card.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/list/plugin_row.dart';
import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
import 'package:golpo/features/plugins/providers/plugin_log_port.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/shell_harness.dart';
import '../../theme/font_loader.dart';

final _now = DateTime.utc(2026, 12, 10, 12);

const _creditSentence = 'Mock Store used 2 credits without your confirmation';

/// A host with one account plugin and one other plugin, the first suspended.
class _Host implements PluginHostPort {
  _Host({this.alerts = const [], this.suspension});

  List<CreditAlert> alerts;
  final PluginSuspension? suspension;
  final alertStream = StreamController<void>.broadcast();
  final acknowledged = <int>[];

  @override
  BundledPluginMode get bundledPlugins => BundledPluginMode.seed;
  @override
  Stream<void> get pluginChanges => const Stream.empty();
  @override
  Stream<PluginAccountChange> get accountChanges => const Stream.empty();
  @override
  Stream<void> get creditAlertChanges => alertStream.stream;

  @override
  Future<List<PluginInstallInfo>> installedPlugins() async => [
    for (final (id, name) in [('a', 'Mock Store'), ('b', 'Quiet Search')])
      PluginInstallInfo(
        pluginId: id,
        name: name,
        version: '1.0.0',
        trust: PluginTrust.firstParty,
        publisher: 'Acme',
        capabilities: const {PluginCapability.search},
      ),
  ];

  @override
  Future<List<PluginStatus>> statuses() async => [
    PluginStatus(
      pluginId: 'a',
      state: const PluginEnabled(),
      userEnabled: true,
      suspension: suspension,
    ),
    const PluginStatus(
      pluginId: 'b',
      state: PluginEnabled(),
      userEnabled: true,
    ),
  ];

  @override
  Future<PluginAccountSnapshot> account(String pluginId) async =>
      PluginAccountSnapshot.unknown;
  @override
  Future<GatewayResult<PluginAccountSnapshot>> refreshAccount(
    String pluginId,
  ) async => const GatewaySuccess(PluginAccountSnapshot.unknown);

  @override
  Future<List<CreditAlert>> creditAlerts({
    String? pluginId,
    bool includeAcknowledged = false,
  }) async => [
    for (final a in alerts)
      if (pluginId == null || a.pluginId == pluginId) a,
  ];

  @override
  Future<bool> acknowledgeCreditAlert(int id) async {
    acknowledged.add(id);
    alerts = [
      for (final a in alerts)
        if (a.id != id) a,
    ];
    alertStream.add(null);
    return true;
  }

  @override
  Future<List<BundledPluginPackage>> bundledPackages() async => const [];
  @override
  Future<Set<String>> seededBundledIds() async => const {};
  @override
  Future<BundledSeedReport> restoreBuiltIns() async =>
      BundledSeedReport(const []);
  @override
  Future<EnableOutcome> enable(String pluginId) async => const Enabled();
  @override
  Future<DisableOutcome> disable(String pluginId) async => const Disabled();
  @override
  Future<RemoveOutcome> remove(String pluginId) async =>
      const RemoveNotInstalled('x');
}

final class _EmptyLogPort implements PluginLogPort {
  @override
  Stream<List<StoredPluginLog>> watchLog(String pluginId) =>
      Stream.value(const []);
  @override
  Future<List<StoredPluginLog>> exportLog(String pluginId) async => const [];
}

CreditAlert _alert() => CreditAlert(
  id: 1,
  pluginId: 'a',
  kind: CreditAlertKind.unconfirmedSpend,
  creditsLost: 2,
  balanceBefore: 5,
  balanceAfter: 3,
  confirmedCredits: 0,
  itemIds: const [],
  raisedAt: _now,
  acknowledgedAt: null,
);

PluginSuspension _suspension(SuspensionReason reason) =>
    PluginSuspension(pluginId: 'a', reason: reason, since: _now);

Future<_Host> _open(
  WidgetTester tester,
  _Host host,
  String location, {
  bool dark = true,
}) async {
  addTearDown(host.alertStream.close);
  tester.platformDispatcher.platformBrightnessTestValue = dark
      ? Brightness.dark
      : Brightness.light;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  await pumpGolpoApp(
    tester,
    location: location,
    overrides: [
      pluginHostPortProvider.overrideWithValue(host),
      pluginLogPortProvider.overrideWithValue(_EmptyLogPort()),
      pluginDetailNowProvider.overrideWithValue(() => _now),
    ],
  );
  return host;
}

_Host _creditDrop() => _Host(
  alerts: [_alert()],
  suspension: _suspension(SuspensionReason.unexplainedCreditDrop),
);

Finder _status(String id) => find.byKey(pluginStatusKey(id));
Finder _text(Finder within, String t) =>
    find.descendant(of: within, matching: find.text(t));

void main() {
  setUpAll(loadGolpoFonts);

  group('plugin list', () {
    testWidgets('a credit pause names the plugin and the credits lost', (
      tester,
    ) async {
      await _open(tester, _creditDrop(), pluginsLocation);
      expect(
        _text(_status('a'), 'Paused after an unexpected credit drop'),
        findsOneWidget,
      );
      expect(_text(_status('a'), _creditSentence), findsOneWidget);
      // The other plugin is unaffected.
      expect(_text(_status('b'), 'Enabled'), findsOneWidget);
    });

    testWidgets('an acknowledged alert leaves a plain reason', (tester) async {
      final host = await _open(tester, _creditDrop(), pluginsLocation);
      host.alerts = const [];
      host.alertStream.add(null);
      await tester.pumpAndSettle();
      expect(_text(_status('a'), _creditSentence), findsNothing);
      expect(
        _text(
          _status('a'),
          'Its credit balance dropped without your confirmation',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a fault pause says why', (tester) async {
      await _open(
        tester,
        _Host(suspension: _suspension(SuspensionReason.repeatedFaults)),
        pluginsLocation,
      );
      expect(
        _text(_status('a'), 'Paused after repeated errors'),
        findsOneWidget,
      );
      expect(
        _text(_status('a'), 'It failed several times in a few minutes'),
        findsOneWidget,
      );
    });

    testWidgets('the row is one node reading the reason', (tester) async {
      final handle = tester.ensureSemantics();
      await _open(tester, _creditDrop(), pluginsLocation);
      expect(
        tester.getSemantics(find.byKey(pluginInfoKey('a'))).label,
        'Mock Store, first-party plugin, '
        'Paused after an unexpected credit drop. $_creditSentence',
      );
      final size = tester.getSize(find.byKey(pluginInfoKey('a')));
      expect(size.height, greaterThanOrEqualTo(44));
      handle.dispose();
    });
  });

  group('plugin detail', () {
    testWidgets('the status and the alert both say what happened', (
      tester,
    ) async {
      await _open(tester, _creditDrop(), pluginDetailLocation('a'));
      expect(
        _text(
          find.byKey(detailStatusKey),
          'Paused after an unexpected credit drop',
        ),
        findsOneWidget,
      );
      expect(
        _text(find.byKey(detailStatusKey), _creditSentence),
        findsOneWidget,
      );
      expect(find.byKey(detailAlertKey(1)), findsOneWidget);
    });

    testWidgets('semantics: live alert text and a 44 pt acknowledge', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _open(tester, _creditDrop(), pluginDetailLocation('a'));
      expect(
        tester.getSemantics(find.byKey(detailStatusKey)).label,
        'Status: Paused after an unexpected credit drop. $_creditSentence',
      );
      final alertText = find.descendant(
        of: find.byKey(detailAlertKey(1)),
        matching: find.text(_creditSentence),
      );
      expect(alertText, findsOneWidget);
      final node = tester.getSemantics(alertText);
      expect(node.label, contains(_creditSentence));
      final ack = find.byKey(detailAlertAcknowledgeKey(1));
      await tester.ensureVisible(ack);
      await tester.pumpAndSettle();
      final size = tester.getSize(ack);
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
      expect(
        tester
            .getSemantics(ack)
            .getSemanticsData()
            .hasAction(SemanticsAction.tap),
        isTrue,
      );
      handle.dispose();
    });

    testWidgets('acknowledging removes the alert and keeps the pause', (
      tester,
    ) async {
      final host = await _open(
        tester,
        _creditDrop(),
        pluginDetailLocation('a'),
      );
      final ack = find.byKey(detailAlertAcknowledgeKey(1));
      await tester.ensureVisible(ack);
      await tester.tap(ack);
      await tester.pumpAndSettle();
      expect(host.acknowledged, [1]);
      expect(find.byKey(detailAlertKey(1)), findsNothing);
      // The status is in the header, above what was scrolled to.
      await tester.drag(find.byKey(detailListKey), const Offset(0, 5000));
      await tester.pumpAndSettle();
      expect(
        _text(
          find.byKey(detailStatusKey),
          'Paused after an unexpected credit drop',
        ),
        findsOneWidget,
      );
    });
  });

  group('goldens', () {
    for (final (name, dark) in [('dark', true), ('light', false)]) {
      testWidgets('the list in $name theme', tags: ['golden'], (tester) async {
        await _open(tester, _creditDrop(), pluginsLocation, dark: dark);
        await expectLater(
          find.byKey(pluginRowKey('a')),
          matchesGoldenFile('goldens/credit_alert_list_$name.png'),
        );
      });

      testWidgets('the detail in $name theme', tags: ['golden'], (
        tester,
      ) async {
        await _open(
          tester,
          _creditDrop(),
          pluginDetailLocation('a'),
          dark: dark,
        );
        await expectLater(
          find.byKey(detailListKey),
          matchesGoldenFile('goldens/credit_alert_detail_$name.png'),
        );
      });
    }
  });
}
