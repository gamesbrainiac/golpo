import 'dart:async';
import 'dart:math' show pow;
import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_access_section.dart';
import 'package:golpo/features/plugins/detail/plugin_account_card.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/features/plugins/detail/plugin_remove_dialog.dart';
import 'package:golpo/features/plugins/detail/plugin_sign_out_dialog.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/progress_sync_visibility.dart';
import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
import 'package:golpo/features/plugins/providers/plugin_log_port.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/shell_harness.dart';

final _now = DateTime.utc(2026, 12, 10, 12);

/// A scripted host behind the port with what the detail screen reads and
/// does.
class DetailHost implements PluginHostPort {
  @override
  BundledPluginMode bundledPlugins = BundledPluginMode.seed;

  final changes = StreamController<void>.broadcast();
  final accountStream = StreamController<PluginAccountChange>.broadcast();
  final alertStream = StreamController<void>.broadcast();

  List<PluginInstallInfo> infos = [];
  List<PluginStatus> status = [];
  final accounts = <String, PluginAccountSnapshot>{};
  List<CreditAlert> alerts = [];
  Object? accountThrows;
  Completer<void>? accountGate;
  GatewayResult<PluginAccountSnapshot>? refreshResult;
  Completer<void>? refreshGate;
  var refreshes = 0;
  EnableOutcome enableOutcome = const Enabled();
  DisableOutcome disableOutcome = const Disabled();
  RemoveOutcome removeOutcome = _removedClean;
  Completer<void>? removeGate;
  Object? removeThrows;
  var removes = 0;
  final enabled = <String>[];
  final disabled = <String>[];
  final acknowledged = <int>[];
  Object? installedThrows;
  Completer<void>? installedGate;

  @override
  Stream<void> get pluginChanges => changes.stream;
  @override
  Stream<PluginAccountChange> get accountChanges => accountStream.stream;
  @override
  Stream<void> get creditAlertChanges => alertStream.stream;

  @override
  Future<List<PluginInstallInfo>> installedPlugins() async {
    await installedGate?.future;
    if (installedThrows != null) throw installedThrows!;
    return List.of(infos);
  }

  @override
  Future<List<PluginStatus>> statuses() async => List.of(status);

  @override
  Future<PluginAccountSnapshot> account(String pluginId) async {
    await accountGate?.future;
    if (accountThrows != null) throw accountThrows!;
    return accounts[pluginId] ?? PluginAccountSnapshot.unknown;
  }

  @override
  Future<GatewayResult<PluginAccountSnapshot>> refreshAccount(
    String pluginId,
  ) async {
    refreshes++;
    await refreshGate?.future;
    return refreshResult ??
        GatewaySuccess(accounts[pluginId] ?? PluginAccountSnapshot.unknown);
  }

  @override
  Future<List<CreditAlert>> creditAlerts({
    String? pluginId,
    bool includeAcknowledged = false,
  }) async => [
    for (final a in alerts)
      if ((pluginId == null || a.pluginId == pluginId) &&
          (includeAcknowledged || !a.acknowledged))
        a,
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
  Future<EnableOutcome> enable(String pluginId) async {
    enabled.add(pluginId);
    return enableOutcome;
  }

  @override
  Future<DisableOutcome> disable(String pluginId) async {
    disabled.add(pluginId);
    return disableOutcome;
  }

  @override
  Future<RemoveOutcome> remove(String pluginId) async {
    removes++;
    await removeGate?.future;
    if (removeThrows != null) throw removeThrows!;
    final outcome = removeOutcome;
    if (outcome is Removed || outcome is RemovedWithLeftovers) {
      // The host drops the plugin before it answers.
      infos = [
        for (final i in infos)
          if (i.pluginId != pluginId) i,
      ];
      status = [
        for (final s in status)
          if (s.pluginId != pluginId) s,
      ];
      changes.add(null);
    }
    return outcome;
  }

  /// Adds (or replaces) a plugin and tells the screen when [notify].
  void put(
    String id, {
    String? name,
    PluginTrust trust = PluginTrust.firstParty,
    Set<PluginCapability> capabilities = const {PluginCapability.search},
    PluginState state = const PluginEnabled(),
    PluginSuspension? suspension,
    String? publisher = 'Acme',
    String version = '1.2.0',
    List<String> network = const [],
    List<String> signIn = const [],
    bool secureStorage = false,
    bool notify = false,
  }) {
    infos = [
      for (final i in infos)
        if (i.pluginId != id) i,
      PluginInstallInfo(
        pluginId: id,
        name: name ?? id,
        version: version,
        trust: trust,
        publisher: publisher ?? '',
        capabilities: capabilities,
        networkDomains: network,
        signInDomains: signIn,
        usesSecureStorage: secureStorage,
      ),
    ];
    status = [
      for (final s in status)
        if (s.pluginId != id) s,
      PluginStatus(
        pluginId: id,
        state: state,
        userEnabled: state is PluginEnabled,
        suspension: suspension,
      ),
    ];
    if (notify) changes.add(null);
  }

  void signedIn(
    String id, {
    String? name = 'Ada',
    int? credits = 120,
    int? owned = 7,
    Duration age = const Duration(minutes: 5),
    bool notify = false,
  }) {
    final snapshot = PluginAccountSnapshot(
      state: PluginAccountState.signedIn,
      summary: PluginAccountSummary(
        signedIn: true,
        displayName: name,
        creditBalance: credits,
        ownedCount: owned,
      ),
      updatedAt: _now.subtract(age),
    );
    accounts[id] = snapshot;
    if (notify) accountStream.add(PluginAccountChange(id, snapshot));
  }
}

class _Launcher implements PluginAccountLauncher {
  final calls = <String>[];
  @override
  Future<void> signIn(String pluginId) async => calls.add('in:$pluginId');
  @override
  Future<void> signOut(String pluginId) async => calls.add('out:$pluginId');
}

CreditAlert _alert(int id, String pluginId, {int lost = 2}) => CreditAlert(
  id: id,
  pluginId: pluginId,
  kind: CreditAlertKind.unconfirmedSpend,
  creditsLost: lost,
  balanceBefore: 5,
  balanceAfter: 3,
  confirmedCredits: 0,
  itemIds: const [],
  raisedAt: _now,
  acknowledgedAt: null,
);

PluginLock _lock(String reason) => PluginLock(
  pluginId: 'a',
  scope: RevocationScope.package,
  subject: '1' * 64,
  reason: reason,
);

final _removedClean = Removed(
  'a',
  RemoveReport(signOut: RemoteSignOut.notNeeded, steps: const []),
);

Future<DetailHost> _open(
  WidgetTester tester,
  void Function(DetailHost host) setUp, {
  String id = 'a',
  PluginAccountLauncher? launcher,
  bool settle = true,
  String? location,
  bool? progressSyncShown,
}) async {
  final host = DetailHost();
  addTearDown(() async {
    await host.changes.close();
    await host.accountStream.close();
    await host.alertStream.close();
  });
  setUp(host);
  await pumpGolpoApp(
    tester,
    location: location ?? pluginDetailLocation(id),
    overrides: [
      pluginHostPortProvider.overrideWithValue(host),
      pluginLogPortProvider.overrideWithValue(_EmptyLogPort()),
      pluginDetailNowProvider.overrideWithValue(() => _now),
      if (progressSyncShown != null)
        progressSyncShownProvider.overrideWithValue(progressSyncShown),
      pluginAccountLauncherProvider.overrideWithValue(launcher),
    ],
    settle: settle,
  );
  return host;
}

/// The log screen's port: an empty log.
final class _EmptyLogPort implements PluginLogPort {
  @override
  Stream<List<StoredPluginLog>> watchLog(String pluginId) =>
      Stream.value(const []);

  @override
  Future<List<StoredPluginLog>> exportLog(String pluginId) async => const [];
}

Finder _text(String t) => find.text(t);
Finder _within(Key k, Finder f) =>
    find.descendant(of: find.byKey(k), matching: f);

Future<void> _scrollTo(WidgetTester tester, Finder f) async {
  await tester.dragUntilVisible(
    f,
    find.byKey(detailListKey),
    const Offset(0, -200),
  );
  await tester.pumpAndSettle();
}

/// An account plugin with everything shown.
void _mockStore(DetailHost h) {
  h
    ..put(
      'a',
      name: 'Mock Store',
      capabilities: {
        PluginCapability.search,
        PluginCapability.account,
        PluginCapability.source,
      },
      network: ['api.mockstore.test', 'cdn.mockstore.test'],
      signIn: ['login.mockstore.test'],
      secureStorage: true,
    )
    ..signedIn('a');
}

void main() {
  group('metadata disclosure (PLG-810)', () {
    testWidgets('a metadata plugin says what it looks up', (tester) async {
      await _open(
        tester,
        (h) => h.put(
          'a',
          name: 'Open Library',
          capabilities: {PluginCapability.metadata},
          network: ['openlibrary.org'],
        ),
      );
      await _scrollTo(tester, find.byKey(detailMetadataDisclosureKey));
      expect(
        tester.widget<Text>(find.byKey(detailMetadataDisclosureKey)).data,
        'Looks up the title and author of books you import',
      );
    });

    testWidgets('other plugins do not say it', (tester) async {
      await _open(tester, (h) => h.put('a', name: 'Mock Store'));
      expect(find.byKey(detailMetadataDisclosureKey), findsNothing);
    });
  });

  group('header, version, publisher and trust', () {
    testWidgets('a first-party plugin shows name, Golpo badge, version', (
      tester,
    ) async {
      await _open(tester, (h) => h.put('a', name: 'Mock Store'));
      expect(_within(detailNameKey, _text('Mock Store')), findsNothing);
      expect(find.byKey(detailNameKey), findsOneWidget);
      expect(_text('Mock Store'), findsOneWidget);
      expect(_within(detailTrustKey, _text('Golpo')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(detailVersionKey)).data, '1.2.0');
      expect(tester.widget<Text>(find.byKey(detailPublisherKey)).data, 'Acme');
      expect(_text('Made and signed by Golpo.'), findsOneWidget);
      expect(
        find.byKey(detailIconKey),
        findsOneWidget,
        reason: 'the icon tile falls back to the initial',
      );
      expect(_text('M'), findsOneWidget);
    });

    testWidgets('an unverified plugin is labelled Unverified', (tester) async {
      await _open(
        tester,
        (h) => h.put('a', trust: PluginTrust.unverified, publisher: 'Someone'),
      );
      expect(_within(detailTrustKey, _text('Unverified')), findsOneWidget);
      expect(_text('Golpo'), findsNothing);
      expect(find.byKey(detailTrustTextKey), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(detailTrustTextKey)).data,
        contains("can't confirm who made"),
      );
      expect(
        tester.widget<Text>(find.byKey(detailPublisherKey)).data,
        'Someone',
      );
    });

    testWidgets('a missing publisher and version read as Unknown', (
      tester,
    ) async {
      await _open(tester, (h) => h.put('a', publisher: null));
      expect(
        tester.widget<Text>(find.byKey(detailPublisherKey)).data,
        'Unknown',
      );
    });

    testWidgets('plugin text is plain text, never markup or links', (
      tester,
    ) async {
      const nasty = '<b>Evil</b> [x](https://evil.test) \u202Egnp.exe';
      await _open(tester, (h) {
        h.put(
          'a',
          name: nasty,
          publisher: '<a href="https://evil.test">Pub</a>',
          capabilities: {PluginCapability.account},
        );
        h.signedIn('a', name: '<i>Ada</i>');
      });
      expect(_text(nasty), findsOneWidget);
      expect(_text('<i>Ada</i>'), findsOneWidget);
      await _scrollTo(tester, find.byKey(detailPublisherKey));
      expect(_text('<a href="https://evil.test">Pub</a>'), findsOneWidget);
      expect(find.byType(RichText), findsWidgets);
      expect(find.byType(InkWell).evaluate().length, greaterThan(0));
      expect(tester.takeException(), isNull);
    });
  });

  group('status and switch', () {
    Future<void> expectStatus(
      WidgetTester tester,
      void Function(DetailHost) setUp,
      String label, {
      String? detail,
      required bool on,
      required bool usable,
    }) async {
      await _open(tester, setUp);
      expect(_within(detailStatusKey, _text(label)), findsOneWidget);
      if (detail != null) {
        expect(_within(detailStatusKey, _text(detail)), findsOneWidget);
      }
      final s = tester.widget<Switch>(find.byKey(detailToggleKey));
      expect(s.value, on);
      expect(s.onChanged != null, usable);
    }

    testWidgets('enabled', (tester) async {
      await expectStatus(
        tester,
        (h) => h.put('a'),
        'Enabled',
        on: true,
        usable: true,
      );
    });

    testWidgets('disabled', (tester) async {
      await expectStatus(
        tester,
        (h) => h.put('a', state: const PluginDisabledByUser()),
        'Disabled',
        on: false,
        usable: true,
      );
    });

    testWidgets('needs update (app too old)', (tester) async {
      await expectStatus(
        tester,
        (h) => h.put(
          'a',
          state: const PluginNeedsUpdate(
            NeedsUpdateKind.appTooOld,
            PackageError(PackageErrorCode.packageApiTooNew),
          ),
        ),
        'Needs update',
        detail: 'Update Golpo to use this plugin',
        on: false,
        usable: false,
      );
    });

    testWidgets('needs update (plugin too old)', (tester) async {
      await expectStatus(
        tester,
        (h) => h.put(
          'a',
          state: const PluginNeedsUpdate(
            NeedsUpdateKind.pluginTooOld,
            PackageError(PackageErrorCode.packageApiUnsupported),
          ),
        ),
        'Needs update',
        detail: 'This plugin is too old for this version of Golpo',
        on: false,
        usable: false,
      );
    });

    testWidgets('damaged', (tester) async {
      await expectStatus(
        tester,
        (h) => h.put('a', state: const PluginInstallDamaged('missing')),
        'Damaged',
        detail: 'This plugin is damaged or has been tampered with',
        on: false,
        usable: false,
      );
    });

    testWidgets('locked by revocation shows the reason, cannot be switched', (
      tester,
    ) async {
      await expectStatus(
        tester,
        (h) => h.put(
          'a',
          trust: PluginTrust.unverified,
          state: PluginLocked(_lock('malicious behaviour')),
        ),
        'Disabled by Golpo: malicious behaviour',
        on: false,
        usable: false,
      );
    });

    testWidgets('revocation list not checked yet', (tester) async {
      await expectStatus(
        tester,
        (h) => h.put('a', state: const PluginRevocationUnverified()),
        'Not checked yet',
        detail:
            "Golpo can't verify its list of blocked plugins, so this plugin "
            'stays off for now',
        on: false,
        usable: false,
      );
      expect(find.textContaining('evoked'), findsNothing);
    });

    testWidgets('paused plugins can still be switched off', (tester) async {
      await expectStatus(
        tester,
        (h) => h.put(
          'a',
          suspension: PluginSuspension(
            pluginId: 'a',
            reason: SuspensionReason.repeatedFaults,
            since: _now,
          ),
        ),
        'Paused after repeated errors',
        on: true,
        usable: true,
      );
    });

    testWidgets('a credit-drop pause says so', (tester) async {
      await expectStatus(
        tester,
        (h) => h.put(
          'a',
          suspension: PluginSuspension(
            pluginId: 'a',
            reason: SuspensionReason.unexplainedCreditDrop,
            since: _now,
          ),
        ),
        'Paused after an unexpected credit drop',
        on: true,
        usable: true,
      );
    });

    testWidgets('switching off asks the host and follows its change', (
      tester,
    ) async {
      final host = await _open(tester, (h) => h.put('a'));
      await tester.tap(find.byKey(detailToggleKey));
      await tester.pumpAndSettle();
      expect(host.disabled, ['a']);
      host.put('a', state: const PluginDisabledByUser(), notify: true);
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(find.byKey(detailToggleKey)).value, isFalse);
      expect(_within(detailStatusKey, _text('Disabled')), findsOneWidget);
    });

    testWidgets('switching on asks the host to enable', (tester) async {
      final host = await _open(
        tester,
        (h) => h.put('a', state: const PluginDisabledByUser()),
      );
      await tester.tap(find.byKey(detailToggleKey));
      await tester.pumpAndSettle();
      expect(host.enabled, ['a']);
    });

    testWidgets('a refused enable says why', (tester) async {
      await _open(tester, (h) {
        h
          ..put('a', name: 'Mock Store', state: const PluginDisabledByUser())
          ..enableOutcome = EnableRefused(
            PluginLocked(_lock('malicious behaviour')),
          );
      });
      await tester.tap(find.byKey(detailToggleKey));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(detailMessageKey),
          matching: _text(
            "Mock Store can't be turned on: Disabled by Golpo: malicious "
            'behaviour',
          ),
        ),
        findsOneWidget,
      );
    });
  });

  group('account card', () {
    testWidgets('signed in shows name, credits, owned count and age', (
      tester,
    ) async {
      await _open(tester, _mockStore);
      expect(find.byKey(accountCardKey), findsOneWidget);
      expect(_within(accountNameKey, _text('Ada')).evaluate(), isEmpty);
      expect(tester.widget<Text>(find.byKey(accountNameKey)).data, 'Ada');
      expect(
        tester.widget<Text>(find.byKey(accountStateKey)).data,
        'Signed in',
      );
      expect(_within(accountCreditsKey, _text('120')), findsOneWidget);
      expect(_within(accountCreditsKey, _text('Credits')), findsOneWidget);
      expect(_within(accountOwnedKey, _text('7')), findsOneWidget);
      expect(_within(accountOwnedKey, _text('Owned books')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(accountUpdatedKey)).data,
        'Last updated 5 minutes ago',
      );
      expect(find.byKey(accountSignOutKey), findsOneWidget);
      expect(find.byKey(accountSignInKey), findsNothing);
      expect(find.byKey(accountRefreshKey), findsOneWidget);
      expect(find.byKey(accountFailureKey), findsNothing);
    });

    testWidgets('credits and owned count show only when reported', (
      tester,
    ) async {
      await _open(tester, (h) {
        h.put('a', capabilities: {PluginCapability.account});
        h.signedIn('a', credits: null, owned: 3, name: null);
      });
      expect(find.byKey(accountCreditsKey), findsNothing);
      expect(find.byKey(accountOwnedKey), findsOneWidget);
      expect(find.byKey(accountNameKey), findsNothing);
      expect(_text('Signed in'), findsOneWidget);
    });

    testWidgets('signed in with nothing reported still says Signed in', (
      tester,
    ) async {
      await _open(tester, (h) {
        h.put('a', capabilities: {PluginCapability.account});
        h.signedIn('a', credits: null, owned: null, name: null);
      });
      expect(find.byKey(accountCreditsKey), findsNothing);
      expect(find.byKey(accountOwnedKey), findsNothing);
      expect(find.byKey(accountStateKey), findsOneWidget);
    });

    testWidgets('signed out offers Sign in and no values', (tester) async {
      await _open(tester, (h) {
        h.put('a', capabilities: {PluginCapability.account});
        h.accounts['a'] = const PluginAccountSnapshot(
          state: PluginAccountState.signedOut,
        );
      });
      expect(
        tester.widget<Text>(find.byKey(accountStateKey)).data,
        'Not signed in',
      );
      expect(find.byKey(accountSignInKey), findsOneWidget);
      expect(find.byKey(accountSignOutKey), findsNothing);
      expect(find.byKey(accountRefreshKey), findsNothing);
      expect(find.byKey(accountCreditsKey), findsNothing);
    });

    testWidgets(
      'an expired sign-in keeps the last values and offers Sign in again',
      (tester) async {
        await _open(tester, (h) {
          h.put('a', capabilities: {PluginCapability.account});
          h.accounts['a'] = PluginAccountSnapshot(
            state: PluginAccountState.authRequired,
            summary: const PluginAccountSummary(
              signedIn: true,
              displayName: 'Ada',
              creditBalance: 9,
            ),
            updatedAt: _now.subtract(const Duration(days: 2)),
          );
        });
        expect(
          tester.widget<Text>(find.byKey(accountStateKey)).data,
          'Sign-in expired',
        );
        expect(tester.widget<Text>(find.byKey(accountNameKey)).data, 'Ada');
        expect(_within(accountCreditsKey, _text('9')), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(accountUpdatedKey)).data,
          'Last updated 2 days ago',
        );
        expect(
          find.widgetWithText(FilledButton, 'Sign in again'),
          findsOneWidget,
        );
      },
    );

    testWidgets('an unknown state offers Sign in and Refresh', (tester) async {
      await _open(
        tester,
        (h) => h.put('a', capabilities: {PluginCapability.account}),
      );
      expect(
        tester.widget<Text>(find.byKey(accountStateKey)).data,
        'Account status unknown',
      );
      expect(find.byKey(accountSignInKey), findsOneWidget);
      expect(find.byKey(accountRefreshKey), findsOneWidget);
      expect(find.byKey(accountUpdatedKey), findsNothing);
    });

    testWidgets('shows progress while the account loads', (tester) async {
      final gate = Completer<void>();
      final host = await _open(tester, (h) {
        _mockStore(h);
        h.accountGate = gate;
      }, settle: false);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(accountLoadingKey), findsOneWidget);
      expect(find.byKey(accountNameKey), findsNothing);
      // The rest of the page is already usable.
      expect(find.byKey(detailNameKey), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(accountLoadingKey), findsNothing);
      expect(find.byKey(accountNameKey), findsOneWidget);
      expect(host.refreshes, 0);
    });

    testWidgets('a failing account read shows a retry that works', (
      tester,
    ) async {
      final host = await _open(tester, (h) {
        _mockStore(h);
        h.accountThrows = StateError('boom');
      });
      expect(find.byKey(accountErrorKey), findsOneWidget);
      expect(_text("Couldn't read the account."), findsOneWidget);
      host.accountThrows = null;
      await tester.tap(find.byKey(accountRetryKey));
      await tester.pumpAndSettle();
      expect(find.byKey(accountErrorKey), findsNothing);
      expect(find.byKey(accountNameKey), findsOneWidget);
    });

    testWidgets('refresh shows progress, then the new values', (tester) async {
      final gate = Completer<void>();
      final host = await _open(tester, (h) {
        _mockStore(h);
        h.refreshGate = gate;
      });
      await tester.tap(find.byKey(accountRefreshKey));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(accountRefreshingKey), findsOneWidget);
      expect(find.byKey(accountRefreshKey), findsNothing);
      // The old values stay while it runs.
      expect(find.byKey(accountNameKey), findsOneWidget);
      host.signedIn('a', credits: 118, age: Duration.zero);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(accountRefreshingKey), findsNothing);
      expect(_within(accountCreditsKey, _text('118')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(accountUpdatedKey)).data,
        'Last updated just now',
      );
      expect(host.refreshes, 1);
    });

    testWidgets(
      'offline: last known values stay with their age, then recover',
      (tester) async {
        final host = await _open(tester, (h) {
          _mockStore(h);
          h.signedIn('a', age: const Duration(hours: 3));
          h.refreshResult = const GatewayFailure(
            GatewayError(code: GatewayErrorCode.network, pluginId: 'a'),
          );
        });
        // Opening while offline shows the cached values and their age.
        expect(
          tester.widget<Text>(find.byKey(accountUpdatedKey)).data,
          'Last updated 3 hours ago',
        );
        await tester.tap(find.byKey(accountRefreshKey));
        await tester.pumpAndSettle();
        expect(
          _within(
            accountFailureKey,
            _text("Couldn't reach the store. Showing the last known values."),
          ),
          findsOneWidget,
        );
        expect(tester.widget<Text>(find.byKey(accountNameKey)).data, 'Ada');
        expect(_within(accountCreditsKey, _text('120')), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(accountUpdatedKey)).data,
          'Last updated 3 hours ago',
        );
        // The button is now "Try again"; the network is back.
        expect(find.byKey(accountRefreshKey), findsNothing);
        host
          ..refreshResult = null
          ..signedIn('a', credits: 130, age: Duration.zero);
        await tester.tap(find.byKey(accountRetryKey));
        await tester.pumpAndSettle();
        expect(find.byKey(accountFailureKey), findsNothing);
        expect(_within(accountCreditsKey, _text('130')), findsOneWidget);
        expect(find.byKey(accountRefreshKey), findsOneWidget);
      },
    );

    for (final (code, text) in [
      (
        GatewayErrorCode.authRequired,
        'Sign in again to refresh. Showing the last known values.',
      ),
      (
        GatewayErrorCode.rateLimited,
        'Refreshed too often. Try again in a moment.',
      ),
      (
        GatewayErrorCode.disabled,
        'Turn the plugin on to refresh. Showing the last known values.',
      ),
      (
        GatewayErrorCode.pluginFault,
        "Couldn't refresh. Showing the last known values.",
      ),
    ]) {
      testWidgets('a failed refresh (${code.name}) keeps values and says why', (
        tester,
      ) async {
        await _open(tester, (h) {
          _mockStore(h);
          h.refreshResult = GatewayFailure(
            GatewayError(
              code: code,
              pluginId: 'a',
              message: code == GatewayErrorCode.pluginFault
                  ? '<b>Store said no</b>'
                  : null,
            ),
          );
        });
        await tester.tap(find.byKey(accountRefreshKey));
        await tester.pumpAndSettle();
        expect(_within(accountFailureKey, _text(text)), findsOneWidget);
        expect(find.byKey(accountCreditsKey), findsOneWidget);
        if (code == GatewayErrorCode.pluginFault) {
          expect(
            _text('The plugin said: <b>Store said no</b>'),
            findsOneWidget,
          );
        }
      });
    }

    testWidgets('follows live changes of the account', (tester) async {
      final host = await _open(tester, _mockStore);
      host.signedIn('a', credits: 99, owned: 8, notify: true);
      await tester.pumpAndSettle();
      expect(_within(accountCreditsKey, _text('99')), findsOneWidget);
      expect(_within(accountOwnedKey, _text('8')), findsOneWidget);
      host.accountStream.add(
        const PluginAccountChange(
          'a',
          PluginAccountSnapshot(state: PluginAccountState.signedOut),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(accountSignInKey), findsOneWidget);
      expect(find.byKey(accountCreditsKey), findsNothing);
    });

    testWidgets('a plugin without the account capability has no card', (
      tester,
    ) async {
      await _open(tester, (h) => h.put('a'));
      expect(find.byKey(accountCardKey), findsNothing);
      expect(_text(accountHeading), findsNothing);
    });

    testWidgets('Sign in and Sign out call the launcher when it is wired', (
      tester,
    ) async {
      final launcher = _Launcher();
      await _open(tester, _mockStore, launcher: launcher);
      await tester.tap(find.byKey(accountSignOutKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(signOutConfirmKey));
      await tester.pumpAndSettle();
      expect(launcher.calls, ['out:a']);

      await _open(tester, (h) {
        h.put('a', capabilities: {PluginCapability.account});
        h.accounts['a'] = const PluginAccountSnapshot(
          state: PluginAccountState.signedOut,
        );
      }, launcher: launcher);
      await tester.tap(find.byKey(accountSignInKey));
      await tester.pumpAndSettle();
      expect(launcher.calls, ['out:a', 'in:a']);
    });

    testWidgets('without a launcher the buttons say it is not available yet', (
      tester,
    ) async {
      await _open(tester, _mockStore);
      await tester.tap(find.byKey(accountSignOutKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(signOutConfirmKey));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(detailMessageKey),
          matching: _text(accountSeamMessage),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the age moves on while the screen is open', (tester) async {
      var now = _now;
      final host = DetailHost();
      addTearDown(host.changes.close);
      addTearDown(host.accountStream.close);
      addTearDown(host.alertStream.close);
      _mockStore(host);
      await pumpGolpoApp(
        tester,
        location: pluginDetailLocation('a'),
        overrides: [
          pluginHostPortProvider.overrideWithValue(host),
          pluginDetailNowProvider.overrideWithValue(() => now),
        ],
      );
      expect(
        tester.widget<Text>(find.byKey(accountUpdatedKey)).data,
        'Last updated 5 minutes ago',
      );
      now = _now.add(const Duration(minutes: 10));
      await tester.pump(const Duration(minutes: 1));
      expect(
        tester.widget<Text>(find.byKey(accountUpdatedKey)).data,
        'Last updated 15 minutes ago',
      );
    });
  });

  group('relative age wording', () {
    test('rounds down and names the unit', () {
      String age(Duration d) => relativeAge(_now.subtract(d), _now);
      expect(age(const Duration(seconds: 20)), 'just now');
      expect(age(const Duration(minutes: 1)), '1 minute ago');
      expect(age(const Duration(minutes: 59)), '59 minutes ago');
      expect(age(const Duration(hours: 1)), '1 hour ago');
      expect(age(const Duration(hours: 23)), '23 hours ago');
      expect(age(const Duration(days: 1)), 'yesterday');
      expect(age(const Duration(days: 9)), '9 days ago');
      expect(age(const Duration(days: 60)), startsWith('on '));
      expect(relativeAge(_now.add(const Duration(hours: 1)), _now), 'just now');
      expect(lastUpdatedText(null, _now), 'Not updated yet');
    });
  });

  group('what this plugin can access', () {
    testWidgets('no network access says so and lists no domains', (
      tester,
    ) async {
      await _open(tester, (h) => h.put('a'));
      await _scrollTo(tester, _text(accessHeading));
      expect(_text(accessHeading), findsOneWidget);
      await _scrollTo(tester, find.byKey(accessSectionKey));
      expect(find.byKey(accessNoNetworkKey), findsOneWidget);
      expect(
        _text("This plugin can't connect to any website."),
        findsOneWidget,
      );
      expect(_text(networkHeading), findsNothing);
      expect(find.byKey(accessSecureStorageKey), findsNothing);
      expect(_text('Search its catalogue'), findsOneWidget);
    });

    testWidgets('lists every exact host in full', (tester) async {
      await _open(tester, (h) {
        h.put('a', network: ['api.mockstore.test', 'cdn.mockstore.test']);
      });
      await _scrollTo(tester, find.byKey(accessSectionKey));
      expect(find.byKey(accessNoNetworkKey), findsNothing);
      expect(_text(networkHeading), findsOneWidget);
      expect(_text('api.mockstore.test'), findsOneWidget);
      expect(_text('cdn.mockstore.test'), findsOneWidget);
    });

    testWidgets('a wildcard is shown as declared and explained', (
      tester,
    ) async {
      await _open(tester, (h) {
        h.put('a', network: ['*.example.com', 'www.gutenberg.org']);
      });
      await _scrollTo(tester, find.byKey(accessSectionKey));
      expect(_text('*.example.com'), findsOneWidget);
      expect(_text('Any subdomain of example.com'), findsOneWidget);
      // Exact hosts carry no explanation.
      expect(_text('www.gutenberg.org'), findsOneWidget);
      expect(find.textContaining('Any subdomain'), findsOneWidget);
    });

    testWidgets('a very long domain wraps and is never cut', (tester) async {
      final long =
          '${List.filled(6, 'subdomain-with-a-long-label').join('.')}.example.test';
      useDevice(tester, phone, textScale: 2);
      await _open(tester, (h) => h.put('a', network: [long]));
      await _scrollTo(tester, find.byKey(accessSectionKey));
      expect(tester.takeException(), isNull);
      final text = tester.widget<Text>(find.text(long));
      expect(text.overflow, isNot(TextOverflow.ellipsis));
      expect(text.maxLines, isNull);
      expect(text.softWrap, isTrue);
    });

    testWidgets('a long list of domains is all there and scrolls', (
      tester,
    ) async {
      final many = [for (var i = 0; i < 25; i++) 'host$i.example.test'];
      await _open(tester, (h) => h.put('a', network: many));
      await _scrollTo(tester, find.byKey(accessSectionKey));
      for (final d in [many.first, many[12], many.last]) {
        await _scrollTo(tester, find.byKey(accessDomainKey(d)));
        expect(_text(d), findsOneWidget);
      }
    });

    testWidgets('sign-in domains read "Signs in at <domain>"', (tester) async {
      await _open(tester, (h) {
        h.put(
          'a',
          capabilities: {PluginCapability.account},
          network: ['login.mockstore.test'],
          signIn: ['login.mockstore.test', 'auth.mockstore.test'],
        );
      });
      await _scrollTo(tester, find.byKey(accessSectionKey));
      expect(_text('Signs in at login.mockstore.test'), findsOneWidget);
      expect(_text('Signs in at auth.mockstore.test'), findsOneWidget);
    });

    testWidgets('secure storage line only when the plugin uses it', (
      tester,
    ) async {
      await _open(tester, (h) => h.put('a', secureStorage: true));
      await _scrollTo(tester, find.byKey(accessSectionKey));
      expect(
        _text('Stores sign-in tokens securely on this device'),
        findsOneWidget,
      );
      await _open(tester, (h) => h.put('a', secureStorage: false));
      await _scrollTo(tester, find.byKey(accessSectionKey));
      expect(find.byKey(accessSecureStorageKey), findsNothing);
    });

    testWidgets('the consent wording and order for a full plugin', (
      tester,
    ) async {
      await _open(tester, _mockStore);
      await _scrollTo(tester, find.byKey(accessSectionKey));
      final texts = [
        'Search its catalogue',
        'Source: find and download audiobooks',
        'Sign in to your account and use credits with your confirmation',
        networkHeading,
        'api.mockstore.test',
        'cdn.mockstore.test',
        'Signs in at login.mockstore.test',
        'Stores sign-in tokens securely on this device',
      ];
      final tops = [for (final t in texts) tester.getTopLeft(find.text(t)).dy];
      expect(tops, orderedEquals([...tops]..sort()), reason: 'in this order');
    });

    testWidgets('every shown capability has its own line', (tester) async {
      await _open(
        tester,
        (h) => h.put('a', capabilities: PluginCapability.values.toSet()),
      );
      await _scrollTo(tester, find.byKey(accessSectionKey));
      expect(
        _text('Texts: find and download ebooks to read alongside audiobooks'),
        findsOneWidget,
      );
      for (final c in PluginCapability.values) {
        if (c == PluginCapability.progressSync) continue;
        expect(_text(capabilityAccessLine(c)), findsOneWidget, reason: c.name);
      }
    });

    testWidgets('progress sync is not promised beside other capabilities', (
      tester,
    ) async {
      await _open(
        tester,
        (h) => h.put(
          'a',
          capabilities: {
            PluginCapability.search,
            PluginCapability.progressSync,
          },
          network: ['api.example.test'],
        ),
      );
      await _scrollTo(tester, find.byKey(accessSectionKey));
      expect(
        _text(capabilityAccessLine(PluginCapability.search)),
        findsOneWidget,
      );
      expect(
        _text(capabilityAccessLine(PluginCapability.progressSync)),
        findsNothing,
      );
      expect(find.textContaining('save your listening progress'), findsNothing);
      // The domain it reaches stays visible.
      expect(find.byKey(accessDomainKey('api.example.test')), findsOneWidget);
    });

    testWidgets('progress sync as the only capability leaves no empty group', (
      tester,
    ) async {
      await _open(
        tester,
        (h) => h.put(
          'a',
          capabilities: {PluginCapability.progressSync},
          network: ['api.example.test'],
        ),
      );
      await _scrollTo(tester, find.byKey(accessSectionKey));
      expect(_text(noFeaturesYetLine), findsOneWidget);
      expect(_text(noCapabilitiesLine), findsNothing);
      expect(find.textContaining('save your listening progress'), findsNothing);
      expect(find.byKey(accessDomainKey('api.example.test')), findsOneWidget);
    });

    testWidgets('progress sync shows its line once the app shows it', (
      tester,
    ) async {
      await _open(
        tester,
        (h) => h.put(
          'a',
          capabilities: {
            PluginCapability.search,
            PluginCapability.progressSync,
          },
        ),
        progressSyncShown: true,
      );
      await _scrollTo(tester, find.byKey(accessSectionKey));
      expect(
        _text(capabilityAccessLine(PluginCapability.progressSync)),
        findsOneWidget,
      );
      expect(
        _text(capabilityAccessLine(PluginCapability.search)),
        findsOneWidget,
      );
    });

    testWidgets('a plugin with no capabilities says so', (tester) async {
      await _open(tester, (h) => h.put('a', capabilities: {}));
      await _scrollTo(tester, find.byKey(accessSectionKey));
      expect(_text(noCapabilitiesLine), findsOneWidget);
    });
  });

  group('credit alerts', () {
    testWidgets('shows this plugin\'s alerts and acknowledges one', (
      tester,
    ) async {
      final host = await _open(tester, (h) {
        _mockStore(h);
        h.alerts = [_alert(1, 'a'), _alert(2, 'other')];
      });
      expect(_text(alertsHeading), findsOneWidget);
      expect(find.byKey(detailAlertKey(1)), findsOneWidget);
      expect(find.byKey(detailAlertKey(2)), findsNothing);
      expect(
        find.text('Mock Store used 2 credits without your confirmation'),
        findsOneWidget,
      );
      await _scrollTo(tester, find.byKey(detailAlertAcknowledgeKey(1)));
      await tester.tap(find.byKey(detailAlertAcknowledgeKey(1)));
      await tester.pumpAndSettle();
      expect(host.acknowledged, [1]);
      expect(find.byKey(detailAlertKey(1)), findsNothing);
      expect(_text(alertsHeading), findsNothing);
    });

    testWidgets('no alerts, no section; a new alert appears live', (
      tester,
    ) async {
      final host = await _open(tester, _mockStore);
      expect(_text(alertsHeading), findsNothing);
      host.alerts = [_alert(5, 'a', lost: 1)];
      host.alertStream.add(null);
      await tester.pumpAndSettle();
      expect(find.byKey(detailAlertKey(5)), findsOneWidget);
      expect(
        find.text('Mock Store used 1 credit without your confirmation'),
        findsOneWidget,
      );
    });
  });

  group('log link', () {
    testWidgets('opens the plugin\'s log screen', (tester) async {
      await _open(tester, (h) => h.put('a'));
      await _scrollTo(tester, find.byKey(detailLogLinkKey));
      await tester.tap(find.byKey(detailLogLinkKey));
      await tester.pumpAndSettle();
      expect(_text('Activity log'), findsWidgets);
      expect(find.byKey(detailListKey), findsNothing);
      expect(_text('Nothing has been logged yet'), findsOneWidget);
    });
  });

  group('remove', () {
    Future<void> openDialog(WidgetTester tester) async {
      await _scrollTo(tester, find.byKey(detailRemoveKey));
      await tester.tap(find.byKey(detailRemoveKey));
      await tester.pumpAndSettle();
    }

    Future<void> confirm(WidgetTester tester) async {
      await tester.pump(
        removeConfirmArmDelay + const Duration(milliseconds: 50),
      );
      await tester.tap(find.byKey(removeConfirmKey));
      await tester.pump();
    }

    testWidgets('the confirmation says what is deleted and what is kept', (
      tester,
    ) async {
      await _open(tester, _mockStore);
      await openDialog(tester);
      expect(find.byKey(removeDialogKey), findsOneWidget);
      expect(_text('Remove Mock Store?'), findsOneWidget);
      expect(
        _text(
          'Golpo signs you out of the store first, then deletes the plugin and '
          'everything it stored on this device: settings, sign-in details and '
          'its log. Books you already downloaded stay in your library.',
        ),
        findsOneWidget,
      );
      expect(find.widgetWithText(TextButton, 'Cancel'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Remove'), findsOneWidget);
    });

    testWidgets('a plugin without an account does not mention signing out', (
      tester,
    ) async {
      await _open(tester, (h) => h.put('a', name: 'Quiet'));
      await openDialog(tester);
      expect(
        _text(
          'Golpo deletes the plugin and everything it stored on this device: '
          'settings, sign-in details and its log. Books you already downloaded '
          'stay in your library.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('focus starts on Cancel and Remove is destructive', (
      tester,
    ) async {
      await _open(tester, _mockStore);
      await openDialog(tester);
      final cancel = tester.widget<TextButton>(find.byKey(removeCancelKey));
      expect(cancel.autofocus, isTrue);
      final remove = tester.widget<FilledButton>(find.byKey(removeConfirmKey));
      expect(
        remove.style?.backgroundColor?.resolve({}),
        isNotNull,
        reason: 'danger colour',
      );
    });

    testWidgets('Remove is disabled until the arm delay passes', (
      tester,
    ) async {
      final host = await _open(tester, _mockStore);
      await openDialog(tester);
      // The dialog has been open for the settle time already (> 600 ms is
      // not guaranteed), so re-open with exact timing.
      await tester.tap(find.byKey(removeCancelKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(detailRemoveKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.widget<FilledButton>(find.byKey(removeConfirmKey)).onPressed,
        isNull,
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        tester.widget<FilledButton>(find.byKey(removeConfirmKey)).onPressed,
        isNotNull,
      );
      expect(host.removes, 0);
    });

    testWidgets('Cancel removes nothing and keeps the screen', (tester) async {
      final host = await _open(tester, _mockStore);
      await openDialog(tester);
      await tester.tap(find.byKey(removeCancelKey));
      await tester.pumpAndSettle();
      expect(find.byKey(removeDialogKey), findsNothing);
      expect(host.removes, 0);
      expect(find.byKey(detailRemoveKey), findsOneWidget);
    });

    testWidgets('tapping outside the dialog cancels', (tester) async {
      final host = await _open(tester, _mockStore);
      await openDialog(tester);
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(find.byKey(removeDialogKey), findsNothing);
      expect(host.removes, 0);
    });

    testWidgets('a double tap on Remove removes once', (tester) async {
      final gate = Completer<void>();
      final host = await _open(tester, (h) {
        _mockStore(h);
        h.removeGate = gate;
      });
      await openDialog(tester);
      await tester.pump(
        removeConfirmArmDelay + const Duration(milliseconds: 50),
      );
      final target = tester.getCenter(find.byKey(removeConfirmKey));
      await tester.tapAt(target);
      await tester.tapAt(target);
      await tester.pump();
      expect(host.removes, 1);
      gate.complete();
      await tester.pumpAndSettle();
      expect(host.removes, 1);
    });

    testWidgets('shows progress and blocks the screen while removing', (
      tester,
    ) async {
      final gate = Completer<void>();
      await _open(tester, (h) {
        _mockStore(h);
        h.removeGate = gate;
      });
      await openDialog(tester);
      await confirm(tester);
      await tester.pump();
      expect(find.byKey(detailRemovingKey), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsWidgets);
      // The page behind stays (no flash to an empty state).
      expect(find.byKey(detailRemoveKey), findsOneWidget);
      expect(find.byKey(detailUnknownKey), findsNothing);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(detailRemovingKey), findsNothing);
    });

    testWidgets('removed: leaves the screen for the list with a message', (
      tester,
    ) async {
      await _open(tester, _mockStore);
      await openDialog(tester);
      await confirm(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(detailNameKey), findsNothing);
      expect(find.byKey(pluginListEmptyKey), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(detailMessageKey),
          matching: _text('Removed Mock Store'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('removed from the list returns to the list', (tester) async {
      final host = await _open(tester, (h) {
        _mockStore(h);
        h.put('b', name: 'Other');
      }, location: pluginsLocation);
      await tester.tap(find.byKey(const ValueKey('plugin-info-a')));
      await tester.pumpAndSettle();
      expect(find.byKey(detailNameKey), findsOneWidget);
      await openDialog(tester);
      await confirm(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(pluginListKey), findsOneWidget);
      expect(_text('Other'), findsOneWidget);
      expect(_text('Mock Store'), findsNothing);
      expect(host.removes, 1);
    });

    for (final (name, signOut, mayRemain) in [
      ('failed', RemoteSignOut.failed, true),
      ('timed out', RemoteSignOut.timedOut, true),
      ('done', RemoteSignOut.done, false),
    ]) {
      testWidgets('remote sign-out $name: the message says so', (tester) async {
        await _open(tester, (h) {
          _mockStore(h);
          h.removeOutcome = Removed(
            'a',
            RemoveReport(signOut: signOut, steps: const []),
          );
        });
        await openDialog(tester);
        await confirm(tester);
        await tester.pumpAndSettle();
        final shown = find.descendant(
          of: find.byKey(detailMessageKey),
          matching: find.byType(Text),
        );
        final text = tester.widget<Text>(shown.first).data!;
        expect(text, startsWith('Removed Mock Store'));
        expect(text.contains("Couldn't sign out of the store"), mayRemain);
        if (mayRemain) {
          expect(text, contains('your session there may still be active'));
        }
      });
    }

    testWidgets('removed with leftovers says what is left and when', (
      tester,
    ) async {
      await _open(tester, (h) {
        _mockStore(h);
        h.removeOutcome = RemovedWithLeftovers(
          'a',
          RemoveReport(
            signOut: RemoteSignOut.notNeeded,
            steps: const [RemoveStepResult('cookies', problem: 'IOException')],
          ),
        );
      });
      await openDialog(tester);
      await confirm(tester);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Removed Mock Store, but some of its data could not be deleted '
          'yet. Golpo will try again the next time it starts.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(pluginListEmptyKey), findsOneWidget);
    });

    testWidgets('leftovers and a failed sign-out say both', (tester) async {
      await _open(tester, (h) {
        _mockStore(h);
        h.removeOutcome = RemovedWithLeftovers(
          'a',
          RemoveReport(
            signOut: RemoteSignOut.failed,
            steps: const [RemoveStepResult('cookies', problem: 'IOException')],
          ),
        );
      });
      await openDialog(tester);
      await confirm(tester);
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          'Golpo will try again the next time it starts. '
          "Couldn't sign out of the store",
        ),
        findsOneWidget,
      );
    });

    testWidgets('failed: stays, says why, and can be retried', (tester) async {
      final host = await _open(tester, (h) {
        _mockStore(h);
        h.removeOutcome = const RemoveFailed('a', 'tombstone', 'IOException');
      });
      await openDialog(tester);
      await confirm(tester);
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.byKey(detailRemoveKey));
      expect(find.byKey(detailRemovingKey), findsNothing);
      expect(
        _text("Couldn't remove Mock Store. It is still installed. Try again."),
        findsWidgets,
      );
      expect(find.byKey(detailRemoveFailedKey), findsOneWidget);
      host.removeOutcome = _removedClean;
      await openDialog(tester);
      await confirm(tester);
      await tester.pumpAndSettle();
      expect(host.removes, 2);
      expect(find.byKey(pluginListEmptyKey), findsOneWidget);
    });

    testWidgets('a host that throws is a failure, not a crash', (tester) async {
      await _open(tester, (h) {
        _mockStore(h);
        h.removeThrows = StateError('boom');
      });
      await openDialog(tester);
      await confirm(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(detailRemoveFailedKey), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('already removed: leaves with a message', (tester) async {
      await _open(tester, (h) {
        _mockStore(h);
        h.removeOutcome = const RemoveNotInstalled('a');
      });
      await openDialog(tester);
      await confirm(tester);
      await tester.pumpAndSettle();
      expect(_text('Mock Store was already removed'), findsOneWidget);
      expect(find.byKey(detailNameKey), findsNothing);
    });
  });

  group('unknown plugin, errors and live updates', () {
    testWidgets('an unknown id shows the not-installed state', (tester) async {
      await _open(tester, (h) => h.put('b'), id: 'nope');
      expect(find.byKey(detailUnknownKey), findsOneWidget);
      expect(_text("This plugin isn't installed"), findsOneWidget);
      expect(find.byKey(detailRemoveKey), findsNothing);
      await tester.tap(find.byKey(detailUnknownBackKey));
      await tester.pumpAndSettle();
      expect(find.byKey(pluginListKey), findsOneWidget);
    });

    testWidgets('a plugin that vanishes while open shows the same state', (
      tester,
    ) async {
      final host = await _open(tester, _mockStore);
      expect(find.byKey(detailNameKey), findsOneWidget);
      host
        ..infos = []
        ..status = []
        ..changes.add(null);
      await tester.pumpAndSettle();
      expect(find.byKey(detailUnknownKey), findsOneWidget);
    });

    testWidgets('a host that could not start says so with the reason', (
      tester,
    ) async {
      await pumpGolpoApp(
        tester,
        location: pluginDetailLocation('a'),
        overrides: [
          pluginHostProvider.overrideWith(
            (ref) async => const PluginHostUnavailable('No keys'),
          ),
        ],
      );
      expect(find.byKey(detailErrorKey), findsOneWidget);
      expect(_text('Plugins could not start'), findsOneWidget);
      expect(_text('No keys'), findsOneWidget);
      expect(find.byKey(detailRetryKey), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failing read shows an error and retry loads again', (
      tester,
    ) async {
      final host = await _open(tester, (h) {
        h.put('a');
        h.installedThrows = StateError('boom');
      });
      expect(_text("Couldn't load this plugin"), findsOneWidget);
      host.installedThrows = null;
      await tester.tap(find.byKey(detailRetryKey));
      await tester.pumpAndSettle();
      expect(find.byKey(detailNameKey), findsOneWidget);
    });

    testWidgets('shows progress while loading', (tester) async {
      final gate = Completer<void>();
      await _open(tester, (h) {
        h.put('a');
        h.installedGate = gate;
      }, settle: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(detailLoadingKey), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(detailNameKey), findsOneWidget);
    });

    testWidgets('follows live changes of the record and state', (tester) async {
      final host = await _open(tester, (h) => h.put('a', name: 'Old Name'));
      expect(_text('Old Name'), findsOneWidget);
      host.put(
        'a',
        name: 'New Name',
        version: '2.0.0',
        trust: PluginTrust.unverified,
        state: const PluginInstallDamaged('x'),
        network: ['api.new.test'],
        notify: true,
      );
      await tester.pumpAndSettle();
      expect(_text('New Name'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(detailVersionKey)).data, '2.0.0');
      expect(_within(detailTrustKey, _text('Unverified')), findsOneWidget);
      expect(_within(detailStatusKey, _text('Damaged')), findsOneWidget);
      await _scrollTo(tester, find.byKey(accessSectionKey));
      expect(_text('api.new.test'), findsOneWidget);
    });
  });

  group('accessibility', () {
    testWidgets('sections are headings and Remove reads "Remove <name>"', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _open(tester, (h) {
        _mockStore(h);
        h.alerts = [_alert(1, 'a')];
      });
      for (final heading in [
        accountHeading,
        alertsHeading,
        accessHeading,
        aboutHeading,
        activityHeading,
      ]) {
        await _scrollTo(tester, _text(heading));
        expect(
          tester
              .getSemantics(_text(heading))
              .getSemanticsData()
              .flagsCollection
              .isHeader,
          isTrue,
          reason: heading,
        );
      }
      await _scrollTo(tester, find.byKey(detailRemoveKey));
      final node = tester.getSemantics(find.byKey(detailRemoveKey));
      expect(node.label, 'Remove Mock Store');
      final data = node.getSemanticsData();
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      final size = tester.getSize(find.byKey(detailRemoveKey));
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(48));
      handle.dispose();
    });

    testWidgets('the account summary reads as one node', (tester) async {
      final handle = tester.ensureSemantics();
      await _open(tester, _mockStore);
      expect(
        find.bySemanticsLabel(
          'Signed in as Ada. Credits 120. Owned books 7. '
          'Last updated 5 minutes ago',
        ),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('status, trust and the switch are announced', (tester) async {
      final handle = tester.ensureSemantics();
      await _open(tester, (h) => h.put('a', name: 'Mock Store'));
      expect(find.bySemanticsLabel('Status: Enabled'), findsOneWidget);
      expect(find.bySemanticsLabel('first-party plugin'), findsOneWidget);
      final node = tester.getSemantics(find.byKey(detailToggleKey));
      expect(node.label, 'Mock Store');
      final data = node.getSemanticsData();
      expect(data.flagsCollection.isToggled, Tristate.isTrue);
      expect(data.flagsCollection.isEnabled, Tristate.isTrue);
      handle.dispose();
    });

    testWidgets('a locked plugin\'s switch is announced as disabled', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _open(tester, (h) {
        h.put('a', state: PluginLocked(_lock('bad')));
      });
      final data = tester
          .getSemantics(find.byKey(detailToggleKey))
          .getSemanticsData();
      expect(data.flagsCollection.isEnabled, Tristate.isFalse);
      handle.dispose();
    });

    testWidgets('any website is read with its explanation as one item', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _open(tester, (h) => h.put('a', network: ['*']));
      await _scrollTo(tester, find.byKey(accessSectionKey));
      expect(
        find.bySemanticsLabel(
          RegExp('^$anyWebsiteLine\n.*It can send what you type into it'),
        ),
        findsOneWidget,
      );
      expect(find.text(networkHeading), findsNothing);
      expect(find.byKey(accessNoNetworkKey), findsNothing);
      handle.dispose();
    });

    testWidgets('a domain with a wildcard announces its explanation', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _open(tester, (h) => h.put('a', network: ['*.example.com']));
      await _scrollTo(tester, find.byKey(accessSectionKey));
      expect(
        find.bySemanticsLabel('*.example.com. Any subdomain of example.com'),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('the screen reader order follows the page', (tester) async {
      final handle = tester.ensureSemantics();
      await _open(tester, _mockStore);
      double top(String label) =>
          tester.getTopLeft(find.bySemanticsLabel(RegExp('^$label')).first).dy;
      expect(top('Status: Enabled'), lessThan(top('Signed in as Ada')));
      handle.dispose();
    });

    testWidgets('every control is at least 48 by 48', (tester) async {
      await _open(tester, (h) {
        _mockStore(h);
        h.alerts = [_alert(1, 'a')];
      });
      final keys = <Key>[
        detailBackKey,
        detailToggleKey,
        accountRefreshKey,
        accountSignOutKey,
        detailAlertAcknowledgeKey(1),
      ];
      for (final k in keys) {
        final s = tester.getSize(find.byKey(k));
        expect(s.height, greaterThanOrEqualTo(48), reason: '$k height');
        expect(s.width, greaterThanOrEqualTo(48), reason: '$k width');
      }
      await _scrollTo(tester, find.byKey(detailLogLinkKey));
      expect(
        tester.getSize(find.byKey(detailLogLinkKey)).height,
        greaterThanOrEqualTo(48),
      );
      await _scrollTo(tester, find.byKey(detailRemoveKey));
      expect(
        tester.getSize(find.byKey(detailRemoveKey)).height,
        greaterThanOrEqualTo(48),
      );
      await tester.tap(find.byKey(detailRemoveKey));
      await tester.pumpAndSettle();
      for (final k in [removeCancelKey, removeConfirmKey]) {
        final s = tester.getSize(find.byKey(k));
        expect(s.height, greaterThanOrEqualTo(48), reason: '$k');
        expect(s.width, greaterThanOrEqualTo(48), reason: '$k');
      }
    });
  });

  group('contrast', () {
    test('Remove text on its danger fill and danger text on the surface', () {
      for (final p in [GolpoPalette.dark, GolpoPalette.light]) {
        expect(_contrast(p.onAccent, p.danger), greaterThanOrEqualTo(4.5));
        expect(_contrast(p.danger, p.surface), greaterThanOrEqualTo(4.5));
        expect(_contrast(p.accent, p.surface), greaterThanOrEqualTo(4.5));
        expect(_contrast(p.positive, p.surface), greaterThanOrEqualTo(4.5));
        expect(_contrast(p.muted, p.surface), greaterThanOrEqualTo(4.5));
      }
    });
  });

  group('layout', () {
    Future<void> check(
      WidgetTester tester, {
      required DeviceModel model,
      required bool landscape,
      double textScale = 1,
      Size? size,
      String? brightness,
    }) async {
      useDevice(
        tester,
        model,
        landscape: landscape,
        cutout: true,
        textScale: textScale,
        size: size,
      );
      if (brightness != null) {
        tester.platformDispatcher.platformBrightnessTestValue = Brightness
            .values
            .firstWhere((b) => b.name == brightness);
      }
      await _open(tester, (h) {
        _mockStore(h);
        h.put(
          'a',
          name: 'Mock Store With A Rather Long Display Name',
          publisher: 'A Publisher With A Very Long Name Ltd',
          capabilities: PluginCapability.values.toSet(),
          network: [
            'api.mockstore.test',
            '*.cdn.mockstore.test',
            'a-really-long-hostname.subdomain.mockstore.example.test',
          ],
          signIn: ['login.mockstore.test'],
          secureStorage: true,
          state: const PluginInstallDamaged('x'),
        );
        h.alerts = [_alert(1, 'a')];
        h.refreshResult = const GatewayFailure(
          GatewayError(code: GatewayErrorCode.network, pluginId: 'a'),
        );
      });
      expect(tester.takeException(), isNull);
      await _scrollTo(tester, find.byKey(accountRefreshKey));
      await tester.tap(find.byKey(accountRefreshKey));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final k in [accessSectionKey, detailLogLinkKey, detailRemoveKey]) {
        await _scrollTo(tester, find.byKey(k));
      }
      expect(tester.takeException(), isNull);
      final width = model.sizeFor(landscape: landscape).width;
      expect(
        tester.getSize(find.byKey(detailRemoveKey)).width,
        lessThanOrEqualTo(720),
      );
      expect(
        tester.getTopRight(find.byKey(detailRemoveKey)).dx,
        lessThanOrEqualTo(size?.width ?? width),
      );
      await tester.tap(find.byKey(detailRemoveKey));
      await tester.pumpAndSettle();
      expect(find.byKey(removeDialogKey), findsOneWidget);
      expect(tester.takeException(), isNull);
    }

    for (final (model, landscape) in [
      (phone, false),
      (phone, true),
      (tablet, false),
      (tablet, true),
    ]) {
      testWidgets(
        '${model.name} ${landscape ? "landscape" : "portrait"}',
        (tester) => check(tester, model: model, landscape: landscape),
      );
    }

    testWidgets('large text on a phone has no overflow', (tester) async {
      await check(tester, model: phone, landscape: false, textScale: 2);
    });

    testWidgets('large text in phone landscape has no overflow', (
      tester,
    ) async {
      await check(tester, model: phone, landscape: true, textScale: 2);
    });

    testWidgets('a narrow 320 point phone has no overflow', (tester) async {
      await check(
        tester,
        model: phone,
        landscape: false,
        textScale: 1.5,
        size: const Size(320, 640),
      );
    });

    for (final brightness in ['dark', 'light']) {
      testWidgets('the $brightness theme draws every section', (tester) async {
        await check(
          tester,
          model: phone,
          landscape: false,
          brightness: brightness,
        );
        expectAppTheme(tester, brightness);
      });
    }
  });
}

double _luminance(Color c) {
  double ch(double v) =>
      v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
}

double _contrast(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}
