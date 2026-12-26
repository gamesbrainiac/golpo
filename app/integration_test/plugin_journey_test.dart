// Device journey: a plugin's whole life in the app (add-plugin-runtime task
// 7.2; features/plugin-management/plugin_journey.feature).
//
// Through the app's own screens: Settings, Plugins, Add plugin, choose a
// package file, read and accept what it asks for, sign in, switch it off and
// on, find a book of its store in Search, switch it off, choose the file of
// its next version, first refuse and then approve the new access, use the new
// version, remove it.
//
// Real on the device: the whole app in real time on the real display, the
// install path (package, signature, hashes, consent, the key pinned for
// updates), the conformance fixture plugin in the native sandbox, its calls
// through the gateway and the secure HTTP client, the library database, the
// app's files and the platform's secure storage, which removal has to empty.
//
// Not real:
//  - the store: made-up answers from an HTTPS server inside this process
//    (support/plugin_world.dart); no request can leave the device;
//  - the system's file picker, which is another app: a stand-in hands over a
//    staged copy, as the picker does;
//  - the store's sign-in page: a stand-in answers with the callback
//    (`sign-in-web-view` is the journey about that sheet).
//
// Installing from a file is compiled into the open edition only, which the
// test copy therefore is (tools/e2e-android/build.sh, tools/e2e-ios/build.sh)
// and which every unflavoured `flutter test` is.
//
// Each step prints one line, "JOURNEY <step>: <what was seen>"; the feature
// file's steps read them, and the first one missing is the step that failed.
//
// On the host it runs through `app/test/e2e/`, with an in-memory secure store.
@Timeout(Duration(seconds: 210))
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/app.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/plugins/add/add_plugin_screen.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';
import 'package:golpo/features/plugins/add/install_source_controls.dart';
import 'package:golpo/features/plugins/add/install_sources.dart';
import 'package:golpo/features/plugins/detail/plugin_account_card.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/detail/plugin_remove_dialog.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/list/plugin_row.dart';
import 'package:golpo/features/plugins/update/permission_diff_sheet.dart';
import 'package:golpo/features/search/search_results.dart';
import 'package:golpo/features/search/search_screen.dart';
import 'package:golpo/features/settings/app_info.dart' show appInfoProvider;
import 'package:golpo/features/settings/settings_screen.dart';
import 'package:golpo/features/settings/theme_mode_controller.dart';
import 'package:golpo/features/updates/update_providers.dart'
    show updateReleasesRepoProvider;
import 'package:golpo/platform/storage_root.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';
import 'package:material_ui/material_ui.dart'
    show FilledButton, MaterialApp, Switch;

import '../test/support/external_link_launcher_override.dart';
import '../test/support/fake_connectivity_source.dart';
import '../test/support/plugin_package.dart';
import '../test/support/shell_harness.dart';
import 'e2e/environment.dart';
import 'support/plugin_world.dart';

const _fixture = '../packages/golpo_plugin_host/test/fixtures/conformance';
const _id = 'test.conformance.store';
const _name = 'Conformance Store (TEST ONLY)';
const _api = 'https://api.example.org/v1';
const _token = 'made-up-token';

/// What the update asks for and version 1.0.0 did not.
const _newDomain = 'covers.example.org';

void _saw(String what) => debugPrint('JOURNEY $what');

/// The fixture plugin as version [version], signed by [signer], in [folder].
/// The bundle names its version to the store, so the store knows which one
/// asked.
Future<File> _package(
  TestSigningKey signer,
  Directory folder,
  String version, {
  List<String> moreDomains = const [],
}) async {
  final manifest = jsonDecode(
    File('$_fixture/manifest.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final permissions = manifest['permissions']! as Map<String, Object?>;
  final source = File('$_fixture/plugin.js').readAsStringSync();
  const agent = 'GolpoConformance/1.0 ';
  expect(source, contains(agent));
  final entries = await signedPackageEntries(
    signer,
    bundle: utf8.encode(source.replaceAll(agent, 'GolpoConformance/$version ')),
    withIcon: false,
    overrides: {
      ...manifest,
      'version': version,
      'permissions': {
        ...permissions,
        'network': [...permissions['network']! as List, ...moreDomains],
      },
    },
  );
  return File('${folder.path}/conformance-$version.golpo')
    ..writeAsBytesSync(buildZip(entries));
}

/// Stands in for the system's file picker: hands over a staged copy of [next].
final class _FilePicker implements PluginPackagePicker {
  _FilePicker(this.staging);

  final Directory staging;
  late File next;
  var picks = 0;

  @override
  Future<File?> pick() async =>
      next.copySync('${staging.path}/${picks++}.golpo');

  @override
  Future<void> discard(File file) async => file.deleteSync();
}

/// Stands in for the store's sign-in page: the listener continues past the
/// warning and signs in at once.
final class _SignsIn implements SignInPresenter {
  @override
  Future<SignInWarningChoice> warnUnverified(
    SignInSheetRequest request, {
    required Future<void> close,
  }) async => SignInWarningChoice.continueToSignIn;

  @override
  Future<SignInSheetResult> present(
    SignInSheetRequest request, {
    required Future<void> close,
  }) async => SignInSheetCompleted(
    callbackUrl: '${request.callback.url}?code=made-up-code',
  );
}

void _serveStore(HttpsHarness https) {
  serveJson(https, '$_api/token', (_) => {'accessToken': _token});
  serveJson(
    https,
    '$_api/account',
    (_) => {'name': 'Nobody', 'credits': 2, 'owned': 0},
  );
  serveJson(https, '$_api/session/revoke', (_) => null);
  serveJson(
    https,
    '$_api/search',
    (uri) => {
      'items': [
        {
          'id': 'b1',
          'title': 'Answer to ${uri.queryParameters['q']}',
          'authors': ['Nobody Real'],
          'narrators': <String>[],
          'durationSeconds': 60,
          'credits': 1,
          'owned': false,
        },
      ],
    },
  );
  // The app's own LibriVox plugin is searched as well and finds nothing.
  serveJson(
    https,
    'https://librivox.org/api/feed/audiobooks',
    (_) => {'books': <Object>[]},
  );
  serveJson(
    https,
    'https://archive.org/advancedsearch.php',
    (_) => {
      'response': {'numFound': 0, 'start': 0, 'docs': <Object>[]},
    },
  );
}

/// Where something of the plugin is stored: the tables with a row that names
/// it, its files, its items in the secure store.
Future<Set<String>> _traces(
  LibraryDatabase database,
  Directory root,
  SecureKeyValueStore secure,
) async {
  final found = <String>{};
  final tables = await database
      .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
      .get();
  for (final table in tables) {
    final name = table.read<String>('name');
    final rows = await database.customSelect('SELECT * FROM "$name"').get();
    if (rows.any((r) => r.data.values.any((v) => '$v'.contains(_id)))) {
      found.add('table $name');
    }
  }
  for (final f in root.listSync(recursive: true)) {
    if (f.path.contains(_id)) found.add('files');
  }
  for (final prefix in ['golpo.plugin.$_id', 'golpo.pluginindex.$_id']) {
    if ((await secure.keysWithPrefix(prefix))!.isNotEmpty) {
      found.add('secure store');
    }
  }
  return found;
}

void main() {
  testWidgets('a plugin is installed from a file, used, updated and removed', (
    tester,
  ) async {
    expect(
      golpoStoreSafe,
      isFalse,
      reason:
          'the store edition cannot install from a file: build the open one',
    );
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    // The mock client of the host's test binding would answer instead.
    HttpOverrides.global = null;
    final root = Directory.systemTemp.createTempSync('golpo-plugin-');
    addTearDown(() => root.deleteSync(recursive: true));
    final outside = Directory.systemTemp.createTempSync('golpo-packages-');
    addTearDown(() => outside.deleteSync(recursive: true));
    final https = (await tester.runAsync(HttpsHarness.start))!;
    addTearDown(https.close);
    _serveStore(https);
    final picker = _FilePicker(outside);
    final secure = journeySecureStore();
    late final File first;
    late final File second;
    await tester.runAsync(() async {
      final signer = await TestSigningKey.fromLabel('plugin journey');
      first = await _package(signer, outside, '1.0.0');
      second = await _package(
        signer,
        outside,
        '1.1.0',
        moreDomains: [_newDomain],
      );
    });
    late final LibraryDatabase database;

    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          themeModeStoreProvider.overrideWithValue(themeStore()),
          appInfoProvider.overrideWithValue(testAppInfo),
          quietConnectivityOverride(),
          quietExternalLinkLauncherOverride(),
          updateReleasesRepoProvider.overrideWithValue(null),
          storageRootProvider.overrideWith(
            (ref) async => AppStorageRoot(root.path),
          ),
          // Opened as the app opens it, but closed by the test after the scope
          // is gone: nothing may still be writing then.
          libraryDatabaseProvider.overrideWith((ref) async {
            await ref.watch(firstFrameProvider.future);
            return database = await ref.read(libraryDatabaseOpenerProvider)(
              AppStorageRoot(root.path),
            );
          }),
          pluginHostBuilderProvider.overrideWith(
            (ref) =>
                (database, directory) => journeyPluginHost(
                  database: database,
                  root: directory,
                  https: https,
                  library: DriftLibraryRepository(
                    database,
                    features: ref.read(libraryFeatureRegistryProvider),
                  ),
                  storageRoot: AppStorageRoot(root.path),
                  signIn: _SignsIn(),
                  secureStore: secure,
                ),
          ),
          pluginPackagePickerProvider.overrideWithValue(picker),
        ],
        child: const PluginHostStarter(child: GolpoApp()),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    await until(
      tester,
      'the plugins start',
      () => container.read(pluginHostProvider).hasValue,
    );
    final handle = container.read(pluginHostProvider).requireValue;
    expect(handle, isA<PluginHostReady>(), reason: '$handle');
    final host = (handle as PluginHostReady).host;

    // ---- what the steps share
    Future<InstalledPlugin?> installed() async =>
        (await tester.runAsync<InstalledPlugin?>(
          () async => (await host.installed.all())
              .where((p) => p.pluginId == _id)
              .firstOrNull,
        ));
    // Never `pumpAndSettle`: the progress bar of an install runs behind the
    // consent screen, so the app is never at rest there.
    Future<void> rest() async {
      for (var i = 0; i < 7; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> shown(String what, Finder finder) =>
        until(tester, what, () => finder.evaluate().isNotEmpty);
    Future<void> tapKey(Key key) async {
      final finder = find.byKey(key);
      await shown('$key', finder);
      await tester.ensureVisible(finder);
      await rest();
      await tester.tap(finder);
    }

    /// Scrolls the list in [screen] from its top until [key] is there.
    Future<void> scrollTo(Key key, Finder screen) async {
      await shown('the page with $key', screen);
      await rest();
      final scrollable = find
          .descendant(of: screen, matching: find.byType(Scrollable))
          .first;
      await tester.drag(scrollable, const Offset(0, 5000));
      await rest();
      await tester.scrollUntilVisible(
        find.byKey(key),
        200,
        scrollable: scrollable,
      );
      await rest();
    }

    bool enabled(Key button) =>
        tester.widget<FilledButton>(find.byKey(button)).onPressed != null;

    Future<void> chooseFile(File package) async {
      picker.next = package;
      await tapKey(pluginAddKey);
      await shown('the Add plugin screen', find.byKey(installFileButtonKey));
      await tapKey(installFileButtonKey);
    }

    Future<String> installResult() async {
      await shown('the result', find.byKey(installResultKey));
      return tester.widget<Text>(find.byKey(installResultKey)).data!;
    }

    /// Switches the plugin on or off on its page, which is open.
    Future<void> switchTo({required bool on}) async {
      final toggle = find.byKey(detailToggleKey);
      await scrollTo(detailToggleKey, find.byKey(detailListKey));
      expect(tester.widget<Switch>(toggle).value, !on);
      await tapKey(detailToggleKey);
      await until(
        tester,
        'the plugin is ${on ? 'on' : 'off'}',
        () =>
            toggle.evaluate().isNotEmpty &&
            tester.widget<Switch>(toggle).value == on,
      );
      expect((await installed())!.enabled, on);
    }

    Future<void> openPlugin() async {
      await tapKey(pluginInfoKey(_id));
      await shown('the plugin page', find.byKey(detailListKey));
      await rest();
    }

    List<ReceivedRequest> searches() => [
      for (final r in https.requestsTo('api.example.org'))
        if (r.path == '/v1/search') r,
    ];

    /// Taps a tab once it takes taps: on iOS a page or dialog that is still
    /// closing swallows them, and the tap would be lost.
    Future<void> tapTab(String name) async {
      final tab = find.byKey(navItemKey(name));
      await until(
        tester,
        'the tab "$name" can be tapped',
        () => tab.hitTestable().evaluate().isNotEmpty,
      );
      await tester.tap(tab);
    }

    /// Types [text] in Search; true when the plugin's result is shown, false
    /// when the search ended without one. (No word of a real title, or the
    /// app's Gutenberg plugin finds it in its catalogue.)
    Future<bool> search(String text) async {
      await tapTab('Search');
      await shown('the Search tab', find.byKey(searchFieldKey));
      // The tap opens the keyboard again: `enterText` alone does nothing in a
      // field that had it before and lost it.
      await tester.tap(find.byKey(searchFieldKey));
      await rest();
      await tester.enterText(find.byKey(searchFieldKey), text);
      final result = find.byKey(searchResultKey(_id, 'b1'));
      final none = find.byKey(searchNoResultsKey);
      await until(
        tester,
        'the search for "$text" ends',
        () =>
            (result.evaluate().isNotEmpty &&
                find.textContaining('Answer to $text').evaluate().isNotEmpty) ||
            none.evaluate().isNotEmpty,
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await rest();
      return result.evaluate().isNotEmpty;
    }

    Future<void> backToSettings() async {
      await tapTab('Settings');
      await rest();
    }

    // ---- install from a file
    await tester.tap(find.byKey(navItemKey('Settings')));
    await rest();
    await scrollTo(pluginsRowKey, find.byType(SettingsScreen));
    await tapKey(pluginsRowKey);
    await scrollTo(pluginAddKey, find.byKey(pluginListKey));
    await chooseFile(first);
    await shown('what the plugin asks for', find.byKey(consentSheetKey));
    await rest();
    expect(find.text('Install $_name?'), findsOneWidget);
    expect(find.byKey(consentWarningKey), findsOneWidget);
    expect(find.byKey(consentAccountWarningKey), findsOneWidget);
    for (final domain in ['api.example.org', 'cdn.example.org']) {
      expect(find.text(domain), findsOneWidget);
    }
    _saw('asked: the consent screen, with both warnings');
    await picture('consent');
    await tapKey(consentRiskKey);
    await until(
      tester,
      'Install can be tapped',
      () => enabled(consentInstallKey),
    );
    expect(await installed(), isNull, reason: 'nothing before the consent');
    await tapKey(consentInstallKey);
    expect(await installResult(), 'Installed $_name');
    final v1 = (await installed())!;
    expect(v1.version, '1.0.0');
    expect(v1.trust, TrustLevel.unverified);
    _saw('installed: 1.0.0 from a file, after the consent screen');

    // ---- sign in, so that there is a secret to remove
    await tapKey(addPluginBackKey);
    await rest();
    await scrollTo(pluginInfoKey(_id), find.byKey(pluginListKey));
    await openPlugin();
    await tapKey(accountSignInKey);
    await shown('the account', find.byKey(accountSignOutKey));

    _saw('signed in: a token in the secure store');

    // ---- enable and search
    await switchTo(on: false);
    await switchTo(on: true);
    expect(await search('qxfirst'), isTrue);
    expect(searches(), isNotEmpty);
    expect(searches().last.header('user-agent'), contains('/1.0.0 '));
    expect(searches().last.header('authorization'), 'Bearer $_token');
    await picture('search');
    _saw('searched: "Answer to qxfirst" from version 1.0.0');

    // ---- disable
    await backToSettings();
    await switchTo(on: false);
    final asked = searches().length;
    expect(await search('qxsecond'), isFalse);
    expect(searches(), hasLength(asked), reason: 'switched off: not asked');
    _saw('disabled: no result and no request');

    // ---- the update: refused, then approved
    await backToSettings();
    await tapKey(detailBackKey);
    await rest();
    for (final approve in [false, true]) {
      await scrollTo(pluginAddKey, find.byKey(pluginListKey));
      await chooseFile(second);
      await shown('what is new', find.byKey(diffSheetKey));
      await rest();
      final added = find.descendant(
        of: find.byKey(diffAddedKey),
        matching: find.byType(Text),
      );
      expect(
        [for (final t in tester.widgetList<Text>(added)) t.data],
        ['New: can contact $_newDomain'],
        reason: 'the new access and nothing else',
      );
      await until(tester, 'Update can be tapped', () => enabled(diffUpdateKey));
      expect((await installed())!.version, '1.0.0');
      if (approve) await picture('new-access');
      await tapKey(approve ? diffUpdateKey : diffCancelKey);
      final said = await installResult();
      final now = (await installed())!;
      expect(now.enabled, isFalse, reason: 'an update switches nothing on');
      if (approve) {
        expect(said, 'Updated $_name');
        expect(now.version, '1.1.0');
      } else {
        expect(said, contains('cancelled'));
        expect(now.version, '1.0.0');
      }
      await tapKey(addPluginBackKey);
      await rest();
    }
    _saw(
      'updated: 1.1.0 only after "New: can contact $_newDomain" was approved',
    );

    // ---- the new version answers, still signed in
    await scrollTo(pluginInfoKey(_id), find.byKey(pluginListKey));
    await openPlugin();
    await switchTo(on: true);
    expect(await search('qxthird'), isTrue);
    expect(searches().last.header('user-agent'), contains('/1.1.0 '));
    expect(searches().last.header('authorization'), 'Bearer $_token');
    _saw('searched again: "Answer to qxthird" from version 1.1.0');

    // ---- remove
    final before = (await tester.runAsync(
      () => _traces(database, root, secure),
    ))!;
    expect(
      before,
      containsAll(['files', 'secure store', 'table plugin_installs']),
      reason: 'or an empty result below would prove nothing',
    );
    await backToSettings();
    await scrollTo(detailRemoveKey, find.byKey(detailListKey));
    await tapKey(detailRemoveKey);
    await shown('the question', find.byKey(removeDialogKey));
    await until(
      tester,
      'Remove can be tapped',
      () => enabled(removeConfirmKey),
    );
    await tapKey(removeConfirmKey);
    await until(
      tester,
      'the plugin is gone from the list',
      () =>
          find.byKey(pluginListKey).evaluate().isNotEmpty &&
          find.byKey(pluginRowKey(_id)).evaluate().isEmpty,
    );
    expect(await installed(), isNull);
    expect(
      await tester.runAsync(() => _traces(database, root, secure)),
      isEmpty,
    );
    expect(await search('qxfourth'), isFalse);
    await picture('removed');
    _saw('removed: nothing left in ${(before.toList()..sort()).join(', ')}');

    // ---- close
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(database.close);
  });
}
