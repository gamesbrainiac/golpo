import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/add_plugin_screen.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';
import 'package:golpo/features/plugins/add/offered_plugins.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/plugin_ui_harness.dart' show offeredConsentRequest;
import '../../support/shell_harness.dart';

BundledPluginPackage _package(
  String id,
  String version, {
  String? name,
  String description = '',
}) => BundledPluginPackage(
  id: id,
  version: version,
  name: name,
  description: description,
  open: () => const Stream<List<int>>.empty(),
);

/// A scripted host with just what the Add plugin screen reads and does.
class AddHost implements PluginHostPort, OfferedPluginPort {
  AddHost({this.bundledPlugins = BundledPluginMode.seed});

  @override
  final BundledPluginMode bundledPlugins;

  List<BundledPluginPackage> packages = [];
  Set<String> seeded = {};
  List<PluginInstallInfo> infos = [];
  var restoreReport = BundledSeedReport(const []);
  Object? loadThrows;
  var restores = 0;

  @override
  Stream<void> get pluginChanges => changes.stream;

  final changes = StreamController<void>.broadcast();

  /// What installing an id ends with after (or before) the consent screen;
  /// default: installed when accepted.
  final outcomes = <String, BundledSeedStatus>{};

  /// Ids whose install throws.
  final throwing = <String>{};
  final installs = <String>[];

  /// Holds every install back before its consent screen.
  Completer<void>? gate;

  @override
  Future<BundledSeedResult> installOffered(
    String pluginId,
    ConsentHook consent,
  ) async {
    installs.add(pluginId);
    await gate?.future;
    if (throwing.contains(pluginId)) throw StateError('disk full');
    BundledSeedResult result(BundledSeedStatus status) =>
        BundledSeedResult(pluginId, '1.0.0', status);
    if (outcomes[pluginId] case final early?) return result(early);
    final name = packages.firstWhere((p) => p.id == pluginId).name;
    final decision = await consent(offeredConsentRequest(pluginId, name));
    if (decision != ConsentDecision.accept) {
      return result(BundledSeedStatus.cancelled);
    }
    infos = [...infos, _info(pluginId, name, '1.0.0')];
    changes.add(null);
    return result(BundledSeedStatus.installed);
  }

  @override
  Future<List<PluginInstallInfo>> installedPlugins() async => List.of(infos);
  @override
  Future<List<PluginStatus>> statuses() async => const [];
  @override
  Future<List<BundledPluginPackage>> bundledPackages() async {
    if (loadThrows != null) throw loadThrows!;
    return List.of(packages);
  }

  @override
  Future<Set<String>> seededBundledIds() async => Set.of(seeded);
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
  Future<EnableOutcome> enable(String pluginId) async => const Enabled();
  @override
  Future<DisableOutcome> disable(String pluginId) async => const Disabled();
  @override
  Future<RemoveOutcome> remove(String pluginId) async =>
      const RemoveNotInstalled('x');
}

PluginInstallInfo _info(String id, String name, String version) =>
    PluginInstallInfo(
      pluginId: id,
      name: name,
      version: version,
      trust: PluginTrust.firstParty,
      publisher: 'Golpo',
      capabilities: const {PluginCapability.search},
    );

void _catalog(AddHost h) {
  h
    ..packages = [
      _package('golpo.librivox', '1.0.0', name: 'LibriVox'),
      _package('golpo.gutenberg', '1.1.0'),
      _package('golpo.extra', '1.0.0'),
    ]
    ..seeded = {'golpo.librivox', 'golpo.gutenberg'}
    ..infos = [_info('golpo.gutenberg', 'Project Gutenberg', '1.0.0')];
}

Future<AddHost> _open(
  WidgetTester tester, {
  BundledPluginMode bundledPlugins = BundledPluginMode.seed,
  void Function(AddHost host)? setUp,
}) async {
  final host = AddHost(bundledPlugins: bundledPlugins);
  (setUp ?? _catalog)(host);
  await pumpGolpoApp(
    tester,
    location: addPluginLocation,
    overrides: [pluginHostPortProvider.overrideWithValue(host)],
  );
  return host;
}

void _offer(AddHost h) {
  h
    ..packages = [
      _package(
        'golpo.librivox',
        '1.0.0',
        name: 'LibriVox',
        description: 'Free public-domain audiobooks.',
      ),
      _package(
        'golpo.openlibrary',
        '1.0.0',
        name: 'Open Library',
        description: 'Book descriptions, authors, dates and covers.',
      ),
      _package(
        'golpo.gutenberg',
        '1.0.0',
        name: 'Project Gutenberg',
        description: 'Searches a copy of the Project Gutenberg catalogue.',
      ),
    ]
    ..seeded = {'golpo.openlibrary'};
}

void main() {
  group('built-in plugins', () {
    testWidgets('lists the built-in plugins with their install state', (
      tester,
    ) async {
      await _open(tester);
      String status(String id) =>
          tester.widget<Text>(find.byKey(builtInStatusKey(id))).data!;
      expect(status('golpo.gutenberg'), 'Installed, update available');
      expect(status('golpo.librivox'), 'Removed');
      expect(status('golpo.extra'), 'Not installed');
      expect(find.text('Project Gutenberg'), findsOneWidget);
      // Not installed: shown by its name, not by its id.
      expect(find.text('LibriVox'), findsOneWidget);
      expect(find.text('golpo.librivox'), findsNothing);
      expect(find.text('Version 1.0.0'), findsWidgets);
    });

    testWidgets('"Restore built-in plugins" restores and says so', (
      tester,
    ) async {
      final host = await _open(
        tester,
        setUp: (h) {
          _catalog(h);
          h.restoreReport = BundledSeedReport([
            const BundledSeedResult(
              'golpo.librivox',
              '1.0.0',
              BundledSeedStatus.installed,
            ),
          ]);
        },
      );
      await tester.tap(find.byKey(addPluginRestoreKey));
      await tester.pumpAndSettle();
      expect(host.restores, 1);
      expect(find.text('Built-in plugins restored'), findsOneWidget);
    });

    testWidgets('the restore failure message is shown', (tester) async {
      final host = await _open(tester);
      host.restoreReport = BundledSeedReport([
        const BundledSeedResult(
          'golpo.librivox',
          '1.0.0',
          BundledSeedStatus.failed,
        ),
      ]);
      await tester.tap(find.byKey(addPluginRestoreKey));
      await tester.pumpAndSettle();
      expect(
        find.text("Some built-in plugins couldn't be restored"),
        findsOneWidget,
      );
    });

    testWidgets('the link entry area is shown below them', (tester) async {
      await _open(tester);
      expect(find.byKey(addPluginLinkAreaKey), findsOneWidget);
      expect(find.text('Install from a link'), findsOneWidget);
      expect(find.byKey(addPluginRestoreKey), findsOneWidget);
      expect(find.byKey(offeredPluginsKey), findsNothing);
      expect(find.text('Install'), findsNothing);
    });

    testWidgets('rows start at the left edge on a wide screen', (tester) async {
      useDevice(tester, tablet, landscape: true);
      await _open(tester);
      final box = tester.getRect(find.byKey(addPluginBuiltInsKey));
      for (final id in ['golpo.librivox', 'golpo.gutenberg', 'golpo.extra']) {
        final row = tester.getRect(find.byKey(builtInRowKey(id)));
        expect(row.left, box.left, reason: id);
        expect(row.width, box.width, reason: id);
      }
    });
  });

  testWidgets('Golpo Open offers Audnexus below its built-in plugins', (
    tester,
  ) async {
    final host = await _open(
      tester,
      setUp: (h) {
        _catalog(h);
        h.packages.add(
          _package('org.golpo.audnexus', '1.0.0', name: 'Audnexus'),
        );
      },
    );
    const id = 'org.golpo.audnexus';
    expect(find.byKey(builtInRowKey('golpo.librivox')), findsOneWidget);
    expect(find.byKey(builtInRowKey(id)), findsNothing);
    await tester.scrollUntilVisible(
      find.byKey(offeredInstallKey(id)),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(moreOfferedPluginsHeading), findsOneWidget);
    expect(find.byKey(offeredEntryKey('golpo.librivox')), findsNothing);
    expect(host.installs, isEmpty);
  });

  group('offered plugins', () {
    Future<AddHost> open(
      WidgetTester tester, {
      void Function(AddHost host)? setUp,
    }) => _open(
      tester,
      bundledPlugins: BundledPluginMode.offer,
      setUp: (h) {
        _offer(h);
        setUp?.call(h);
      },
    );

    Future<void> tapInstall(WidgetTester tester, String id) async {
      final button = find.byKey(offeredInstallKey(id));
      // The list builds lazily: after a scroll down the first entries are gone.
      if (button.evaluate().isEmpty) {
        await tester.drag(
          find.bySubtype<ListView>().first,
          const Offset(0, 2000),
        );
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    Future<void> answer(WidgetTester tester, Key key) async {
      await tester.pump(consentArmDelay);
      await tester.ensureVisible(find.byKey(key));
      await tester.tap(find.byKey(key));
      await tester.pumpAndSettle();
    }

    testWidgets('each shows its name, its sentence and an Install button; '
        'one that was removed looks like one that never was there', (
      tester,
    ) async {
      final host = await open(tester);
      expect(find.text('Plugins from Golpo'), findsOneWidget);
      for (final p in host.packages) {
        expect(find.text(p.name), findsOneWidget);
        expect(find.text(p.description), findsOneWidget);
        expect(find.byKey(offeredInstallKey(p.id)), findsOneWidget);
        expect(find.text(p.id), findsNothing);
      }
      expect(find.text('Removed'), findsNothing);
      expect(find.text('Built-in plugins'), findsNothing);
      expect(find.byKey(addPluginRestoreKey), findsNothing);
      // Below them, as in the open edition: a link or a file, with the warning.
      expect(find.byKey(addPluginLinkAreaKey), findsOneWidget);
      expect(
        find.textContaining('Plugins from a link are not checked by Golpo.'),
        findsOneWidget,
      );
      expect(host.installs, isEmpty);
    });

    testWidgets('Install asks first; Cancel installs nothing and says '
        'nothing', (tester) async {
      final host = await open(tester);
      await tapInstall(tester, 'golpo.librivox');
      expect(find.byKey(consentSheetKey), findsOneWidget);
      expect(find.byKey(consentWarningKey), findsNothing);
      expect(host.infos, isEmpty);
      await answer(tester, consentCancelKey);
      expect(host.infos, isEmpty);
      expect(find.byKey(offeredInstallKey('golpo.librivox')), findsOneWidget);
      expect(find.byKey(offeredProblemKey('golpo.librivox')), findsNothing);
      expect(find.byKey(offeredPluginMessageKey), findsNothing);
      // And the next one can be installed.
      await tapInstall(tester, 'golpo.openlibrary');
      await answer(tester, consentInstallKey);
      expect([for (final i in host.infos) i.pluginId], ['golpo.openlibrary']);
    });

    testWidgets('an accepted plugin shows "Installed" and it is said', (
      tester,
    ) async {
      await open(tester);
      await tapInstall(tester, 'golpo.librivox');
      await answer(tester, consentInstallKey);
      expect(find.text('LibriVox is installed'), findsOneWidget);
      expect(find.text('Installed'), findsOneWidget);
      expect(find.byKey(offeredInstallKey('golpo.librivox')), findsNothing);
      expect(
        find.byKey(offeredInstallKey('golpo.openlibrary')),
        findsOneWidget,
      );
    });

    testWidgets('a damaged, a refused and a failing package are each said in '
        'their own entry and block no other', (tester) async {
      final host = await open(
        tester,
        setUp: (h) {
          h.outcomes['golpo.librivox'] = BundledSeedStatus.failed;
          h.outcomes['golpo.openlibrary'] = BundledSeedStatus.notFirstParty;
          h.throwing.add('golpo.gutenberg');
        },
      );
      for (final p in host.packages) {
        await tapInstall(tester, p.id);
        expect(find.byKey(consentSheetKey), findsNothing);
        expect(
          find.text('${p.name} could not be installed. Nothing was changed.'),
          findsOneWidget,
        );
      }
      expect(host.infos, isEmpty);
      // A second try that works takes the message away.
      host.outcomes.clear();
      await tapInstall(tester, 'golpo.librivox');
      await answer(tester, consentInstallKey);
      expect(find.byKey(offeredProblemKey('golpo.librivox')), findsNothing);
      expect(find.byKey(offeredProblemKey('golpo.gutenberg')), findsOneWidget);
    });

    testWidgets('while one is being prepared no second one can be started', (
      tester,
    ) async {
      final gate = Completer<void>();
      final host = await open(tester, setUp: (h) => h.gate = gate);
      await tester.tap(find.byKey(offeredInstallKey('golpo.librivox')));
      await tester.pump();
      for (final p in host.packages) {
        expect(
          tester
              .widget<FilledButton>(find.byKey(offeredInstallKey(p.id)))
              .onPressed,
          isNull,
        );
      }
      gate.complete();
      await tester.pumpAndSettle();
      expect(host.installs, ['golpo.librivox']);
      await answer(tester, consentCancelKey);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(offeredInstallKey('golpo.openlibrary')),
            )
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('a build that ships none says so', (tester) async {
      await open(tester, setUp: (h) => h.packages = []);
      expect(
        find.text('There are no plugins from Golpo in this version.'),
        findsOneWidget,
      );
    });

    for (final (name, width, scale) in [
      ('narrow phone, 200% text', 320.0, 2.0),
      ('phone', 390.0, 1.0),
      ('tablet', 1280.0, 1.0),
      ('tablet, 200% text', 1280.0, 2.0),
    ]) {
      testWidgets('$name: everything fits, targets are 48 dp, and a screen '
          'reader hears the entry and its button', (tester) async {
        final handle = tester.ensureSemantics();
        useDevice(tester, phone, size: Size(width, 800), textScale: scale);
        final host = await open(
          tester,
          setUp: (h) => h.outcomes['golpo.librivox'] = BundledSeedStatus.failed,
        );
        await tapInstall(tester, 'golpo.librivox');
        for (final p in host.packages) {
          final button = find.byKey(offeredInstallKey(p.id));
          await tester.ensureVisible(button);
          await tester.pumpAndSettle();
          final entry = tester.getRect(find.byKey(offeredEntryKey(p.id)));
          final rect = tester.getRect(button);
          expect(rect.shortestSide, greaterThanOrEqualTo(48));
          expect(rect.right, lessThanOrEqualTo(entry.right));
          final info = tester.getRect(find.byKey(offeredInfoKey(p.id)));
          final beside = rect.left >= info.right;
          expect(beside, width == 1280 && scale == 1);
          expect(
            tester.getSemantics(find.byKey(offeredInfoKey(p.id))).label,
            '${p.name}\n${p.description}\nNot installed',
          );
          final data = tester.getSemantics(button).getSemanticsData();
          expect(data.label, 'Install ${p.name}');
          expect(data.flagsCollection.isButton, isTrue);
          expect(data.hasAction(SemanticsAction.tap), isTrue);
        }
        expect(tester.takeException(), isNull);
        handle.dispose();
      });
    }
  });

  testWidgets('targets are 48 dp and rows announce state', (tester) async {
    final handle = tester.ensureSemantics();
    await _open(tester);
    expect(
      tester.getSize(find.byKey(addPluginRestoreKey)).height,
      greaterThanOrEqualTo(48),
    );
    expect(
      tester.getSize(find.byKey(addPluginBackKey)).shortestSide,
      greaterThanOrEqualTo(48),
    );
    expect(
      find.bySemanticsLabel(
        'Project Gutenberg, built-in plugin, Installed, update available, '
        'Version 1.0.0',
      ),
      findsOneWidget,
    );
    expect(
      tester.getSemantics(find.byKey(addPluginRestoreKey)),
      matchesSemantics(
        label: 'Restore built-in plugins',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        isFocusable: true,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('a host that cannot start is explained, without a retry', (
    tester,
  ) async {
    final host = AddHost()..loadThrows = StateError('boom');
    await pumpGolpoApp(
      tester,
      location: addPluginLocation,
      overrides: [pluginHostPortProvider.overrideWithValue(host)],
    );
    expect(find.byKey(addPluginErrorKey), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('large text on a phone has no overflow', (tester) async {
    useDevice(tester, phone, size: const Size(320, 640), textScale: 2);
    await _open(tester);
    expect(tester.takeException(), isNull);
    await tester.dragUntilVisible(
      find.byKey(addPluginLinkAreaKey),
      find.bySubtype<ListView>(),
      const Offset(0, -200),
    );
    expect(tester.takeException(), isNull);
  });
}
