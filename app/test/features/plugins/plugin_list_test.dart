import 'dart:async';
import 'dart:math' show pow;
import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/add_plugin_screen.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';
import 'package:golpo/features/plugins/add/offered_plugins.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart'
    show detailNameKey;
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/list/plugin_row.dart';
import 'package:golpo/features/plugins/progress_sync_visibility.dart';
import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/plugin_ui_harness.dart' as ui;
import '../../support/shell_harness.dart';

/// A scripted host behind the port, with just what the list reads and does.
class ListHost implements PluginHostPort {
  @override
  BundledPluginMode bundledPlugins = BundledPluginMode.seed;

  final changes = StreamController<void>.broadcast();
  List<PluginInstallInfo> infos = [];
  List<PluginStatus> status = [];
  EnableOutcome enableOutcome = const Enabled();
  DisableOutcome disableOutcome = const Disabled();
  Object? actionThrows;
  Object? loadThrows;
  Completer<void>? gate;
  final restoreReport = BundledSeedReport(const []);
  final enabled = <String>[];
  final disabled = <String>[];
  var restores = 0;

  @override
  Stream<void> get pluginChanges => changes.stream;

  @override
  Future<List<PluginInstallInfo>> installedPlugins() async {
    if (loadThrows != null) throw loadThrows!;
    return List.of(infos);
  }

  @override
  Future<List<PluginStatus>> statuses() async => List.of(status);

  @override
  Future<EnableOutcome> enable(String pluginId) async {
    enabled.add(pluginId);
    await gate?.future;
    if (actionThrows != null) throw actionThrows!;
    return enableOutcome;
  }

  @override
  Future<DisableOutcome> disable(String pluginId) async {
    disabled.add(pluginId);
    await gate?.future;
    if (actionThrows != null) throw actionThrows!;
    return disableOutcome;
  }

  @override
  Future<BundledSeedReport> restoreBuiltIns() async {
    restores++;
    return restoreReport;
  }

  @override
  Stream<PluginAccountChange> get accountChanges => const Stream.empty();
  @override
  Future<PluginAccountSnapshot> account(String pluginId) async =>
      PluginAccountSnapshot.unknown;
  @override
  Future<GatewayResult<PluginAccountSnapshot>> refreshAccount(
    String pluginId,
  ) async => const GatewaySuccess(PluginAccountSnapshot.unknown);
  @override
  Stream<void> get creditAlertChanges => const Stream.empty();
  @override
  Future<List<CreditAlert>> creditAlerts({
    String? pluginId,
    bool includeAcknowledged = false,
  }) async => const [];
  @override
  Future<bool> acknowledgeCreditAlert(int id) async => false;
  @override
  Future<List<BundledPluginPackage>> bundledPackages() async => const [];
  @override
  Future<Set<String>> seededBundledIds() async => const {};
  @override
  Future<RemoveOutcome> remove(String pluginId) async =>
      const RemoveNotInstalled('x');

  /// Adds (or replaces) a plugin and tells the screen.
  void put(
    String id, {
    String? name,
    PluginTrust trust = PluginTrust.firstParty,
    Set<PluginCapability> capabilities = const {PluginCapability.search},
    PluginState state = const PluginEnabled(),
    PluginSuspension? suspension,
    String? publisher = 'Acme',
    String? iconPath,
    bool notify = false,
  }) {
    infos = [
      for (final i in infos)
        if (i.pluginId != id) i,
      PluginInstallInfo(
        pluginId: id,
        name: name ?? id,
        version: '1.2.0',
        trust: trust,
        publisher: publisher ?? '',
        capabilities: capabilities,
        iconPath: iconPath,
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
}

PluginSuspension _suspended(SuspensionReason reason) => PluginSuspension(
  pluginId: 'x',
  reason: reason,
  since: DateTime.utc(2026, 12),
);

PluginLock _lock(String reason) => PluginLock(
  pluginId: 'x',
  scope: RevocationScope.package,
  subject: '1' * 64,
  reason: reason,
);

Future<ListHost> _open(
  WidgetTester tester,
  void Function(ListHost host) setUp, {
  bool settle = true,
  bool? progressSyncShown,
}) async {
  final host = ListHost();
  addTearDown(host.changes.close);
  setUp(host);
  await pumpGolpoApp(
    tester,
    location: pluginsLocation,
    overrides: [
      pluginHostPortProvider.overrideWithValue(host),
      if (progressSyncShown != null)
        progressSyncShownProvider.overrideWithValue(progressSyncShown),
    ],
    settle: settle,
  );
  return host;
}

Finder _row(String id) => find.byKey(pluginRowKey(id));
Finder _within(String id, Finder f) =>
    find.descendant(of: _row(id), matching: f);
Switch _switch(WidgetTester tester, String id) =>
    tester.widget<Switch>(find.byKey(pluginToggleKey(id)));

/// A list of every state, one plugin each.
void _allStates(ListHost h) {
  h
    ..put('on', name: 'Mock Store')
    ..put('off', name: 'Quiet Search', state: const PluginDisabledByUser())
    ..put(
      'old-app',
      name: 'Futuristic',
      state: const PluginNeedsUpdate(
        NeedsUpdateKind.appTooOld,
        PackageError(PackageErrorCode.packageApiTooNew),
      ),
    )
    ..put(
      'old-plugin',
      name: 'Ancient',
      state: const PluginNeedsUpdate(
        NeedsUpdateKind.pluginTooOld,
        PackageError(PackageErrorCode.packageApiUnsupported),
      ),
    )
    ..put('bad', name: 'Broken', state: const PluginInstallDamaged('missing'))
    ..put(
      'revoked',
      name: 'Bad Actor',
      trust: PluginTrust.unverified,
      state: PluginLocked(_lock('malicious behaviour')),
    )
    ..put(
      'unchecked',
      name: 'Unchecked',
      state: const PluginRevocationUnverified(),
    )
    ..put(
      'flaky',
      name: 'Flaky Search',
      suspension: _suspended(SuspensionReason.repeatedFaults),
    )
    ..put(
      'credits',
      name: 'Credit Drop',
      suspension: _suspended(SuspensionReason.unexplainedCreditDrop),
    );
}

void main() {
  group('statuses', () {
    testWidgets('each state shows its label and its toggle', (tester) async {
      await _open(tester, _allStates);

      Finder status(String id) => find.byKey(pluginStatusKey(id));
      void label(String id, String text, {String? detail}) {
        expect(
          find.descendant(of: status(id), matching: find.text(text)),
          findsOneWidget,
          reason: '$id shows "$text"',
        );
        if (detail != null) {
          expect(
            find.descendant(of: status(id), matching: find.text(detail)),
            findsOneWidget,
          );
        }
      }

      label('on', 'Enabled');
      label('off', 'Disabled');
      label(
        'old-app',
        'Needs update',
        detail: 'Update Golpo to use this plugin',
      );
      label(
        'old-plugin',
        'Needs update',
        detail: 'This plugin is too old for this version of Golpo',
      );
      label(
        'bad',
        'Damaged',
        detail: 'This plugin is damaged or has been tampered with',
      );
      label('revoked', 'Disabled by Golpo: malicious behaviour');
      label(
        'unchecked',
        'Not checked yet',
        detail:
            "Golpo can't verify its list of blocked plugins, so this plugin "
            'stays off for now',
      );
      label('flaky', 'Paused after repeated errors');
      label('credits', 'Paused after an unexpected credit drop');

      // A plugin not revoked is never described as revoked.
      expect(
        find.descendant(
          of: status('unchecked'),
          matching: find.textContaining('evoked'),
        ),
        findsNothing,
      );
    });

    testWidgets('toggle position and availability follow the state', (
      tester,
    ) async {
      await _open(tester, _allStates);
      // id: (on, usable)
      const expected = {
        'on': (true, true),
        'off': (false, true),
        'old-app': (false, false),
        'old-plugin': (false, false),
        'bad': (false, false),
        'revoked': (false, false),
        'unchecked': (false, false),
        // Paused: the user's switch is still on and can be turned off.
        'flaky': (true, true),
        'credits': (true, true),
      };
      for (final MapEntry(key: id, value: (on, usable)) in expected.entries) {
        final s = _switch(tester, id);
        expect(s.value, on, reason: '$id value');
        expect(s.onChanged != null, usable, reason: '$id usable');
      }
    });

    testWidgets('a disabled plugin that is also suspended shows Disabled', (
      tester,
    ) async {
      await _open(tester, (h) {
        h.put(
          'p',
          state: const PluginDisabledByUser(),
          suspension: _suspended(SuspensionReason.repeatedFaults),
        );
      });
      expect(find.text('Disabled'), findsOneWidget);
      expect(find.textContaining('Paused'), findsNothing);
    });
  });

  group('row content', () {
    testWidgets('shows name, version, publisher, trust badge', (tester) async {
      await _open(tester, (h) {
        h
          ..put('a', name: 'Mock Store', publisher: 'Golpo')
          ..put(
            'b',
            name: 'Hobby Plugin',
            trust: PluginTrust.unverified,
            publisher: 'Some Person',
          );
      });
      expect(_within('a', find.text('Mock Store')), findsOneWidget);
      expect(_within('a', find.text('Version 1.2.0 · Golpo')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(pluginTrustKey('a')),
          matching: find.text('Golpo'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(pluginTrustKey('b')),
          matching: find.text('Unverified'),
        ),
        findsOneWidget,
      );
      expect(
        _within('b', find.text('Version 1.2.0 · Some Person')),
        findsOneWidget,
      );
    });

    testWidgets('a plugin without a publisher shows only the version', (
      tester,
    ) async {
      await _open(tester, (h) => h.put('a', publisher: null));
      expect(find.text('Version 1.2.0'), findsOneWidget);
    });

    testWidgets('capability chips show in a fixed order with their labels', (
      tester,
    ) async {
      // Progress sync has no chip while the app does not show it (see
      // progress_sync_visibility.dart); the other five keep their order.
      final shown = [
        for (final c in PluginCapability.values)
          if (c != PluginCapability.progressSync) c,
      ];
      await _open(tester, (h) {
        h.put(
          'a',
          capabilities: {
            PluginCapability.texts,
            PluginCapability.progressSync,
            PluginCapability.account,
            PluginCapability.search,
            PluginCapability.metadata,
            PluginCapability.source,
          },
        );
      });
      final labels = [
        for (final c in shown)
          (tester.getTopLeft(find.byKey(pluginChipKey('a', c))), c),
      ];
      final order =
          ([...labels]..sort(
                (a, b) => a.$1.dy != b.$1.dy
                    ? a.$1.dy.compareTo(b.$1.dy)
                    : a.$1.dx.compareTo(b.$1.dx),
              ))
              .map((e) => e.$2)
              .toList();
      expect(order, shown);
      for (final text in ['Search', 'Source', 'Account', 'Metadata', 'Texts']) {
        expect(_within('a', find.text(text)), findsOneWidget, reason: text);
      }
      expect(_within('a', find.text('Progress sync')), findsNothing);
    });

    testWidgets(
      'a plugin whose only capability is progress sync has no chips',
      (tester) async {
        await _open(
          tester,
          (h) => h.put('a', capabilities: {PluginCapability.progressSync}),
        );
        expect(_row('a'), findsOneWidget);
        expect(
          find.byKey(pluginChipKey('a', PluginCapability.progressSync)),
          findsNothing,
        );
        expect(_within('a', find.text('Progress sync')), findsNothing);
        expect(
          find.textContaining('save your listening progress'),
          findsNothing,
        );
      },
    );

    testWidgets('progress sync gets its chip once the app shows it', (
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
      expect(_within('a', find.text('Progress sync')), findsOneWidget);
      expect(_within('a', find.text('Search')), findsOneWidget);
    });

    testWidgets('a plugin with no capabilities shows no chips', (tester) async {
      await _open(tester, (h) => h.put('a', capabilities: const {}));
      expect(find.byType(CapabilityChip), findsNothing);
    });

    testWidgets('plugin text is plain text, never markup', (tester) async {
      await _open(tester, (h) {
        h.put(
          'a',
          name: '<b>Bold</b> & [link](http://x)',
          publisher: '<i>Pub</i>',
        );
      });
      expect(find.text('<b>Bold</b> & [link](http://x)'), findsOneWidget);
      expect(find.textContaining('<i>Pub</i>'), findsOneWidget);
    });

    testWidgets('a very long name truncates without overflow', (tester) async {
      await _open(tester, (h) => h.put('a', name: 'Long ' * 60));
      expect(tester.takeException(), isNull);
      final text = tester.widget<Text>(
        _within('a', find.textContaining('Long')),
      );
      expect(text.maxLines, 2);
      expect(text.overflow, TextOverflow.ellipsis);
    });

    testWidgets('a missing or unreadable icon falls back to the initial', (
      tester,
    ) async {
      await _open(tester, (h) {
        h
          ..put('a', name: 'mock', iconPath: '/no/such/icon.png')
          ..put('b', name: 'Zed');
      });
      // The image load fails on real time, outside the fake clock.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      for (final (id, letter) in [('a', 'M'), ('b', 'Z')]) {
        expect(
          find.descendant(
            of: find.byKey(pluginIconKey(id)),
            matching: find.text(letter),
          ),
          findsOneWidget,
          reason: id,
        );
      }
    });

    testWidgets('plugins are listed by name', (tester) async {
      await _open(tester, (h) {
        h
          ..put('z', name: 'Zebra')
          ..put('a', name: 'apple');
      });
      expect(
        tester.getTopLeft(_row('a')).dy,
        lessThan(tester.getTopLeft(_row('z')).dy),
      );
    });
  });

  group('toggle', () {
    testWidgets('switching on asks the host to enable', (tester) async {
      final host = await _open(tester, (h) {
        h.put('p', state: const PluginDisabledByUser());
      });
      await tester.tap(find.byKey(pluginToggleKey('p')));
      await tester.pumpAndSettle();
      expect(host.enabled, ['p']);
      expect(host.disabled, isEmpty);
      expect(find.byKey(pluginMessageKey), findsNothing);
    });

    testWidgets('switching off asks the host to disable', (tester) async {
      final host = await _open(tester, (h) => h.put('p'));
      await tester.tap(find.byKey(pluginToggleKey('p')));
      await tester.pumpAndSettle();
      expect(host.disabled, ['p']);
      expect(host.enabled, isEmpty);
    });

    testWidgets('the switch moves when the host reports the change', (
      tester,
    ) async {
      final host = await _open(tester, (h) {
        h.put('p', state: const PluginDisabledByUser());
      });
      expect(_switch(tester, 'p').value, isFalse);
      host.put('p', notify: true);
      await tester.pumpAndSettle();
      expect(_switch(tester, 'p').value, isTrue);
      expect(find.text('Enabled'), findsOneWidget);
    });

    testWidgets('while it runs the switch shows progress and ignores taps', (
      tester,
    ) async {
      final host = await _open(tester, (h) {
        h
          ..put('p', state: const PluginDisabledByUser())
          ..gate = Completer<void>();
      });
      await tester.tap(find.byKey(pluginToggleKey('p')));
      await tester.pump();
      expect(find.byKey(pluginToggleBusyKey('p')), findsOneWidget);
      expect(find.byKey(pluginToggleKey('p')), findsNothing);
      // The target is still there but cannot be used.
      await tester.tap(find.byKey(pluginToggleBusyKey('p')));
      await tester.pump();
      expect(host.enabled, ['p']);

      host.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(pluginToggleBusyKey('p')), findsNothing);
      expect(find.byKey(pluginToggleKey('p')), findsOneWidget);
    });

    testWidgets('a refused enable restores the switch and says why', (
      tester,
    ) async {
      final host = await _open(tester, (h) {
        h.put('p', name: 'Mock Store', state: const PluginDisabledByUser());
      });
      host.enableOutcome = EnableRefused(
        PluginLocked(_lock('malicious behaviour')),
      );
      await tester.tap(find.byKey(pluginToggleKey('p')));
      await tester.pumpAndSettle();
      expect(_switch(tester, 'p').value, isFalse);
      expect(
        find.text(
          "Mock Store can't be turned on: Disabled by Golpo: malicious behaviour",
        ),
        findsOneWidget,
      );
    });

    testWidgets('a failed action restores the switch and says so', (
      tester,
    ) async {
      final host = await _open(tester, (h) => h.put('p', name: 'Mock Store'));
      host.actionThrows = StateError('boom');
      await tester.tap(find.byKey(pluginToggleKey('p')));
      await tester.pumpAndSettle();
      expect(_switch(tester, 'p').value, isTrue);
      expect(
        find.text("Couldn't change Mock Store. Try again."),
        findsOneWidget,
      );
      expect(find.byKey(pluginToggleBusyKey('p')), findsNothing);
    });

    testWidgets('a plugin that is gone says so', (tester) async {
      final host = await _open(tester, (h) => h.put('p', name: 'Mock Store'));
      host.disableOutcome = const PluginUnknown();
      await tester.tap(find.byKey(pluginToggleKey('p')));
      await tester.pumpAndSettle();
      expect(find.text('Mock Store is no longer installed'), findsOneWidget);
    });

    testWidgets('a locked plugin cannot be toggled', (tester) async {
      final host = await _open(tester, (h) {
        h.put('p', state: PluginLocked(_lock('malicious behaviour')));
      });
      await tester.tap(find.byKey(pluginToggleKey('p')));
      await tester.pumpAndSettle();
      expect(host.enabled, isEmpty);
      expect(host.disabled, isEmpty);
    });
  });

  group('empty, loading and error', () {
    testWidgets('no plugins shows the empty state with both actions', (
      tester,
    ) async {
      await _open(tester, (_) {});
      expect(find.byKey(pluginListEmptyKey), findsOneWidget);
      expect(find.text('Add plugin'), findsOneWidget);
      expect(find.text('Restore built-in plugins'), findsOneWidget);
      expect(find.byKey(pluginListKey), findsNothing);
    });

    testWidgets('restore built-in plugins asks the host and reports', (
      tester,
    ) async {
      final host = await _open(tester, (_) {});
      await tester.tap(find.byKey(pluginRestoreKey));
      await tester.pumpAndSettle();
      expect(host.restores, 1);
      expect(
        find.text('There are no built-in plugins to restore'),
        findsOneWidget,
      );
    });

    testWidgets('the empty state fills in live when a plugin appears', (
      tester,
    ) async {
      final host = await _open(tester, (_) {});
      host.put('p', name: 'Mock Store', notify: true);
      await tester.pumpAndSettle();
      expect(find.byKey(pluginListEmptyKey), findsNothing);
      expect(find.text('Mock Store'), findsOneWidget);
    });

    group('where the plugins are offered', () {
      setUp(() => ui.pluginScenario.offerPlugins());

      testWidgets('they come first, then "Add plugin", and no restore', (
        tester,
      ) async {
        useDevice(tester, phone);
        await ui.openPluginScreen(tester, pluginsLocation);
        expect(find.text('No plugins installed'), findsOneWidget);
        ui.expectOfferedEntries(tester);
        expect(find.text('Restore built-in plugins'), findsNothing);
        final add = find.byKey(pluginAddKey);
        await tester.ensureVisible(add);
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(add).dy,
          greaterThan(tester.getBottomLeft(find.byKey(offeredPluginsKey)).dy),
        );
        await tester.tap(add);
        await tester.pumpAndSettle();
        expect(find.byType(AddPluginScreen), findsOneWidget);
      });

      testWidgets('installing one leads to the list, which says so; the '
          'others are under "Add plugin"', (tester) async {
        useDevice(tester, phone);
        await ui.openPluginScreen(tester, pluginsLocation);
        await ui.tapOfferedInstall(tester, 'LibriVox');
        await ui.answerConsent(tester, consentInstallKey);
        expect(find.byKey(pluginListEmptyKey), findsNothing);
        expect(find.byKey(pluginRowKey('org.golpo.librivox')), findsOneWidget);
        expect(find.text('LibriVox is installed'), findsOneWidget);
        expect(find.byKey(offeredPluginsKey), findsNothing);
      });

      testWidgets('a cancelled and a damaged one leave the screen as it was', (
        tester,
      ) async {
        ui.pluginScenario.damaged.add('org.golpo.openlibrary');
        useDevice(tester, phone);
        await ui.openPluginScreen(tester, pluginsLocation);
        await ui.tapOfferedInstall(tester, 'LibriVox');
        await ui.answerConsent(tester, consentCancelKey);
        await ui.tapOfferedInstall(tester, 'Open Library');
        expect(
          find.text(
            'Open Library could not be installed. Nothing was changed.',
          ),
          findsOneWidget,
        );
        expect(find.byKey(pluginListEmptyKey), findsOneWidget);
        expect(ui.offeredInstallButton('LibriVox'), findsOneWidget);
        expect(ui.pluginScenario.plugins, isEmpty);
      });
    });

    testWidgets('shows progress while loading', (tester) async {
      await _open(tester, (h) => h.gate = null, settle: false);
      expect(find.byKey(pluginListLoadingKey), findsOneWidget);
      expect(find.bySemanticsLabel('Loading plugins'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byKey(pluginListLoadingKey), findsNothing);
    });

    testWidgets('a failing read shows the error and retry loads again', (
      tester,
    ) async {
      final host = await _open(tester, (h) {
        h
          ..put('p', name: 'Mock Store')
          ..loadThrows = StateError('db down');
      });
      expect(find.byKey(pluginListErrorKey), findsOneWidget);
      expect(find.text("Couldn't load plugins"), findsOneWidget);
      expect(find.text('Mock Store'), findsNothing);

      host.loadThrows = null;
      await tester.tap(find.byKey(pluginListRetryKey));
      await tester.pumpAndSettle();
      expect(find.byKey(pluginListErrorKey), findsNothing);
      expect(find.text('Mock Store'), findsOneWidget);
    });

    testWidgets('a later failing read keeps the last list on screen', (
      tester,
    ) async {
      final host = await _open(tester, (h) => h.put('p', name: 'Mock Store'));
      host.loadThrows = StateError('db down');
      host.changes.add(null);
      await tester.pumpAndSettle();
      expect(find.text('Mock Store'), findsOneWidget);
      expect(find.byKey(pluginListErrorKey), findsNothing);
    });

    testWidgets('a host that could not start says so with the reason and '
        'offers no retry', (tester) async {
      await pumpGolpoApp(
        tester,
        location: pluginsLocation,
        overrides: [
          pluginHostProvider.overrideWith(
            (ref) async => const PluginHostUnavailable('No keys'),
          ),
        ],
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(pluginListErrorKey), findsOneWidget);
      expect(find.text('Plugins could not start'), findsOneWidget);
      expect(find.text('No keys'), findsOneWidget);
      expect(find.byKey(pluginListRetryKey), findsNothing);
    });

    testWidgets('a host that is still starting shows the loading state', (
      tester,
    ) async {
      final start = Completer<PluginHostHandle>();
      await pumpGolpoApp(
        tester,
        location: pluginsLocation,
        settle: false,
        overrides: [pluginHostProvider.overrideWith((ref) => start.future)],
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(pluginListLoadingKey), findsOneWidget);
      expect(find.byKey(pluginListErrorKey), findsNothing);
      start.complete(const PluginHostUnavailable('No keys'));
      await tester.pumpAndSettle();
      expect(find.text('Plugins could not start'), findsOneWidget);
    });
  });

  group('navigation', () {
    testWidgets('Settings has a Plugins row that opens the list', (
      tester,
    ) async {
      final host = ListHost()..put('p', name: 'Mock Store');
      addTearDown(host.changes.close);
      await pumpGolpoApp(
        tester,
        location: AppRoutes.settings,
        overrides: [pluginHostPortProvider.overrideWithValue(host)],
      );
      await tester.scrollUntilVisible(
        find.byKey(pluginsRowKey),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      // Clear of the navigation bar, which overlaps the list's end.
      await tester.drag(
        find.bySubtype<ListView>().first,
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(pluginsRowKey));
      await tester.pumpAndSettle();
      expect(find.byKey(pluginListKey), findsOneWidget);
      expect(find.text('Mock Store'), findsOneWidget);

      await tester.tap(find.byKey(pluginsBackKey));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(pluginsRowKey),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(pluginsRowKey), findsOneWidget);
    });

    testWidgets('tapping a plugin opens its detail route', (tester) async {
      await _open(tester, (h) => h.put('mock.store', name: 'Mock Store'));
      await tester.tap(find.byKey(pluginInfoKey('mock.store')));
      await tester.pumpAndSettle();
      expect(find.byKey(pluginListKey), findsNothing);
      expect(find.byKey(detailNameKey), findsOneWidget);
      expect(find.text('Mock Store'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(pluginListKey), findsOneWidget);
    });

    testWidgets('Add plugin opens the add route, also from the empty state', (
      tester,
    ) async {
      await _open(tester, (h) => h.put('p'));
      await tester.ensureVisible(find.byKey(pluginAddKey));
      await tester.tap(find.byKey(pluginAddKey));
      await tester.pumpAndSettle();
      expect(find.byKey(pluginListKey), findsNothing);
      expect(find.text('Add plugin'), findsOneWidget);
    });

    testWidgets('Add plugin in the empty state opens the add route', (
      tester,
    ) async {
      await _open(tester, (_) {});
      await tester.tap(find.byKey(pluginAddKey));
      await tester.pumpAndSettle();
      expect(find.byKey(pluginListEmptyKey), findsNothing);
    });

    testWidgets('the edition that offers its plugins shows the same list', (
      tester,
    ) async {
      await _open(tester, (h) {
        h
          ..bundledPlugins = BundledPluginMode.offer
          ..put('p', name: 'Mock Store');
      });
      expect(find.text('Mock Store'), findsOneWidget);
      expect(find.byKey(pluginAddKey), findsOneWidget);
    });
  });

  group('accessibility', () {
    testWidgets('the row announces name, trust level and state together', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _open(tester, (h) {
        h
          ..put('a', name: 'Mock Store')
          ..put(
            'b',
            name: 'Hobby',
            trust: PluginTrust.unverified,
            state: const PluginDisabledByUser(),
          )
          ..put(
            'c',
            name: 'Flaky Search',
            suspension: _suspended(SuspensionReason.repeatedFaults),
          );
      });
      expect(
        tester.getSemantics(find.byKey(pluginInfoKey('a'))),
        matchesSemantics(
          label: 'Mock Store, first-party plugin, Enabled',
          isButton: true,
          hasTapAction: true,
        ),
      );
      expect(
        tester.getSemantics(find.byKey(pluginInfoKey('b'))).label,
        'Hobby, unverified plugin, Disabled',
      );
      expect(
        tester.getSemantics(find.byKey(pluginInfoKey('c'))).label,
        'Flaky Search, first-party plugin, Paused after repeated errors. '
        'It failed several times in a few minutes',
      );
      handle.dispose();
    });

    testWidgets('the toggle is a switch reading the name and its position', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _open(tester, (h) {
        h
          ..put('on', name: 'Mock Store')
          ..put('off', name: 'Quiet', state: const PluginDisabledByUser())
          ..put('bad', name: 'Broken', state: const PluginInstallDamaged('x'));
      });
      SemanticsNode node(String id) =>
          tester.getSemantics(find.byKey(pluginToggleKey(id)));
      final on = node('on');
      expect(on.label, 'Mock Store');
      expect(on.getSemanticsData().flagsCollection.isToggled, Tristate.isTrue);
      expect(on.getSemanticsData().flagsCollection.isEnabled, Tristate.isTrue);
      final off = node('off');
      expect(off.label, 'Quiet');
      expect(
        off.getSemanticsData().flagsCollection.isToggled,
        Tristate.isFalse,
      );
      expect(
        node('bad').getSemanticsData().flagsCollection.isEnabled,
        Tristate.isFalse,
      );
      handle.dispose();
    });

    testWidgets('a capability chip reads as "<label> capability"', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _open(tester, (h) {
        h.put(
          'g',
          name: 'Gutenberg',
          capabilities: {PluginCapability.texts, PluginCapability.search},
        );
      });
      expect(
        tester
            .getSemantics(
              find.byKey(pluginChipKey('g', PluginCapability.texts)),
            )
            .label,
        'Texts capability',
      );
      expect(
        tester
            .getSemantics(
              find.byKey(pluginChipKey('g', PluginCapability.search)),
            )
            .label,
        'Search capability',
      );
      handle.dispose();
    });

    testWidgets('the targets are at least 48 by 48', (tester) async {
      await _open(tester, (h) {
        h
          ..put('a', name: 'Mock Store')
          ..put('b', name: 'Busy')
          ..gate = Completer<void>();
      });
      Size toggleArea(String id) => tester.getSize(
        find
            .ancestor(
              of: find.byKey(pluginToggleKey(id)),
              matching: find.byType(ConstrainedBox),
            )
            .first,
      );
      expect(toggleArea('a').width, greaterThanOrEqualTo(48));
      expect(toggleArea('a').height, greaterThanOrEqualTo(48));
      expect(
        tester.getSize(find.byKey(pluginInfoKey('a'))).height,
        greaterThanOrEqualTo(48),
      );
      for (final key in [pluginAddKey, pluginsBackKey]) {
        final s = tester.getSize(find.byKey(key));
        expect(s.height, greaterThanOrEqualTo(48), reason: '$key');
        expect(s.width, greaterThanOrEqualTo(48), reason: '$key');
      }
    });

    testWidgets('the busy switch keeps a 48 point target', (tester) async {
      await _open(tester, (h) {
        h
          ..put('a', state: const PluginDisabledByUser())
          ..gate = Completer<void>();
      });
      await tester.tap(find.byKey(pluginToggleKey('a')));
      await tester.pump();
      final box = tester.getSize(
        find
            .ancestor(
              of: find.byKey(pluginToggleBusyKey('a')),
              matching: find.byType(ConstrainedBox),
            )
            .first,
      );
      expect(box.width, greaterThanOrEqualTo(48));
      expect(box.height, greaterThanOrEqualTo(48));
    });

    testWidgets('status text keeps its contrast on the surface', (
      tester,
    ) async {
      for (final p in [GolpoPalette.dark, GolpoPalette.light]) {
        for (final c in [p.positive, p.muted, p.accent, p.danger]) {
          expect(_contrast(c, p.surface), greaterThanOrEqualTo(4.5));
        }
      }
    });
  });

  group('layout', () {
    Future<void> check(
      WidgetTester tester, {
      required DeviceModel model,
      required bool landscape,
      double textScale = 1,
      String? brightness,
    }) async {
      useDevice(
        tester,
        model,
        landscape: landscape,
        cutout: true,
        textScale: textScale,
      );
      if (brightness != null) {
        tester.platformDispatcher.platformBrightnessTestValue = Brightness
            .values
            .firstWhere((b) => b.name == brightness);
      }
      await _open(tester, _allStates);
      expect(tester.takeException(), isNull);
      // Everything can be reached by scrolling and nothing overflows.
      final list = find.byKey(pluginListKey);
      await tester.dragUntilVisible(
        find.byKey(pluginAddKey),
        list,
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final rowWidth = tester.getSize(_row('on')).width;
      expect(rowWidth, lessThanOrEqualTo(720));
      expect(
        tester.getTopRight(find.byKey(pluginAddKey)).dx,
        lessThanOrEqualTo(model.sizeFor(landscape: landscape).width),
      );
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
      useDevice(tester, phone, size: const Size(320, 640), textScale: 1.5);
      await _open(tester, _allStates);
      expect(tester.takeException(), isNull);
    });

    for (final brightness in ['dark', 'light']) {
      testWidgets('the $brightness theme draws every state', (tester) async {
        await check(
          tester,
          model: phone,
          landscape: false,
          brightness: brightness,
        );
        expectAppTheme(tester, brightness);
      });
    }

    testWidgets('the empty state has no overflow at large text', (
      tester,
    ) async {
      useDevice(tester, phone, landscape: true, textScale: 2);
      await _open(tester, (_) {});
      expect(tester.takeException(), isNull);
    });

    testWidgets('the error state has no overflow in phone landscape', (
      tester,
    ) async {
      useDevice(tester, phone, landscape: true, textScale: 2);
      await pumpGolpoApp(
        tester,
        location: pluginsLocation,
        overrides: [
          pluginHostProvider.overrideWith(
            (ref) async => const PluginHostUnavailable(
              'Built-in plugins are not signed for release',
            ),
          ),
        ],
      );
      expect(tester.takeException(), isNull);
    });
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
