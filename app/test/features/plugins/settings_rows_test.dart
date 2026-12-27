import 'dart:async';
import 'dart:ui' show CheckedState, Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/detail/plugin_settings_section.dart';
import 'package:golpo/features/plugins/detail/plugin_settings_text.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/features/plugins/providers/plugin_settings.dart';
import 'package:golpo/features/plugins/providers/plugin_settings_port.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/shell_harness.dart';

/// A host that lists one plugin, enough for the detail screen.
class _Host implements PluginHostPort {
  _Host(this.info, this.state);

  PluginInstallInfo info;
  PluginState state;

  @override
  BundledPluginMode get bundledPlugins => BundledPluginMode.seed;
  @override
  Stream<void> get pluginChanges => const Stream.empty();
  @override
  Future<List<PluginInstallInfo>> installedPlugins() async => [info];
  @override
  Future<List<PluginStatus>> statuses() async => [
    PluginStatus(
      pluginId: info.pluginId,
      state: state,
      userEnabled: state is PluginEnabled,
    ),
  ];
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
  Future<bool> acknowledgeCreditAlert(int id) async => true;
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
      RemoveNotInstalled(pluginId);
}

/// An in-memory settings store with switches for failure and delay.
class _Store implements PluginSettingsPort {
  _Store([Map<String, Object?> initial = const {}]) : values = {...initial};

  final Map<String, Object?> values;
  final changes = StreamController<void>.broadcast();
  final writes = <(String, Object)>[];
  final resets = <String>[];
  var reads = 0;
  Object? readThrows;
  Object? writeThrows;
  SettingWriteStatus writeStatus = SettingWriteStatus.saved;
  Completer<void>? writeGate;

  @override
  Stream<void> settingsChanges(String pluginId) => changes.stream;

  @override
  Future<Map<String, Object?>> readSettings(String pluginId) async {
    reads++;
    if (readThrows != null) throw readThrows!;
    return {...values};
  }

  @override
  Future<SettingWriteStatus> writeSetting(
    String pluginId,
    String key,
    Object value,
  ) async {
    await writeGate?.future;
    if (writeThrows != null) throw writeThrows!;
    writes.add((key, value));
    if (writeStatus == SettingWriteStatus.saved) {
      values[key] = value;
      changes.add(null);
    }
    return writeStatus;
  }

  @override
  Future<SettingWriteStatus> resetSetting(String pluginId, String key) async {
    await writeGate?.future;
    if (writeThrows != null) throw writeThrows!;
    resets.add(key);
    values.remove(key);
    changes.add(null);
    return SettingWriteStatus.saved;
  }

  @override
  Future<bool> isSecretSet(String pluginId, String key) async => false;
  @override
  Future<SecretWriteStatus> writeSecret(
    String pluginId,
    String key,
    String value,
  ) async => SecretWriteStatus.saved;
  @override
  Future<SecretWriteStatus> removeSecret(String pluginId, String key) async =>
      SecretWriteStatus.saved;
}

SettingField _string(String key, String label, [String def = 'hello']) =>
    SettingField(
      key: key,
      label: label,
      type: SettingType.string,
      defaultValue: def,
    );

SettingField _bool(String key, String label, {bool def = false}) =>
    SettingField(
      key: key,
      label: label,
      type: SettingType.boolean,
      defaultValue: def,
    );

SettingField _int(String key, String label, [int def = 5]) => SettingField(
  key: key,
  label: label,
  type: SettingType.integer,
  defaultValue: def,
);

SettingField _enum(String key, String label, {String def = 'us'}) =>
    SettingField(
      key: key,
      label: label,
      type: SettingType.enumeration,
      defaultValue: def,
      options: const [
        SettingOption(value: 'us', label: 'United States'),
        SettingOption(value: 'uk', label: 'United Kingdom'),
        SettingOption(value: 'de', label: 'Germany'),
      ],
    );

final _all = [
  _enum('region', 'Region'),
  _bool('adult', 'Show adult titles'),
  _string('nickname', 'Nickname', 'reader'),
  _int('pageSize', 'Page size', 20),
];

Future<_Store> _open(
  WidgetTester tester, {
  List<SettingField>? settings,
  Map<String, Object?> stored = const {},
  PluginState state = const PluginEnabled(),
  _Store? store,
  bool settle = true,
}) async {
  final s = store ?? _Store(stored);
  addTearDown(s.changes.close);
  final host = _Host(
    PluginInstallInfo(
      pluginId: 'a',
      name: 'Mock Store',
      version: '1.0.0',
      trust: PluginTrust.firstParty,
      publisher: 'Acme',
      capabilities: const {PluginCapability.search},
      settings: settings ?? _all,
    ),
    state,
  );
  await pumpGolpoApp(
    tester,
    location: pluginDetailLocation('a'),
    overrides: [
      pluginHostPortProvider.overrideWithValue(host),
      pluginSettingsPortProvider.overrideWithValue(s),
    ],
    settle: settle,
  );
  return s;
}

Future<void> _scrollTo(WidgetTester tester, Finder f) async {
  await tester.dragUntilVisible(
    f,
    find.byKey(detailListKey),
    const Offset(0, -200),
  );
  await tester.pumpAndSettle();
}

Finder _control(String key) => find.byKey(settingControlKey(key));

Future<void> _show(WidgetTester tester, String key) =>
    _scrollTo(tester, find.byKey(settingRowKey(key)));

String _value(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(settingValueKey(key))).data!;

Future<void> _editText(WidgetTester tester, String key, String text) async {
  await _show(tester, key);
  await tester.tap(_control(key));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(settingsEditorFieldKey), text);
  await tester.pump();
}

Future<void> _saveEditor(WidgetTester tester) async {
  await tester.tap(find.byKey(settingsEditorSaveKey));
  await tester.pumpAndSettle();
}

String _repeat(String s, int n) => List.filled(n, s).join();

/// The section heading in the detail list (the app's own Settings tab uses
/// the same word).
Finder _heading() => find.descendant(
  of: find.byKey(detailListKey),
  matching: find.text(settingsHeading),
);

void main() {
  group('parsing and resolving', () {
    final str = _string('s', 'S');
    final num = _int('n', 'N');

    test('strings count code points, not UTF-16 units', () {
      expect(
        parseSettingInput(str, _repeat('a', 500)),
        isA<SettingInputValid>(),
      );
      expect(
        parseSettingInput(str, _repeat('a', 501)),
        isA<SettingInputInvalid>(),
      );
      expect(
        parseSettingInput(str, _repeat('\u{1F600}', 500)),
        isA<SettingInputValid>(),
      );
      expect(
        parseSettingInput(str, _repeat('\u{1F600}', 501)),
        isA<SettingInputInvalid>(),
      );
      expect(parseSettingInput(str, ''), isA<SettingInputValid>());
      expect(
        (parseSettingInput(str, '  x ') as SettingInputValid).value,
        '  x ',
        reason: 'strings are not trimmed',
      );
    });

    test('integers: digits, optional minus, safe range', () {
      Object? ok(String s) => switch (parseSettingInput(num, s)) {
        SettingInputValid(:final value) => value,
        SettingInputInvalid(:final message) => message,
      };
      expect(ok('0'), 0);
      expect(ok(' 42 '), 42);
      expect(ok('-7'), -7);
      expect(ok('007'), 7);
      expect(ok('9007199254740991'), 9007199254740991);
      expect(ok('-9007199254740991'), -9007199254740991);
      expect(ok('9007199254740992'), integerOutOfRangeMessage);
      expect(ok('99999999999999999999999999'), integerOutOfRangeMessage);
      expect(ok(''), integerInvalidMessage);
      expect(ok('   '), integerInvalidMessage);
      expect(ok('abc'), integerInvalidMessage);
      expect(ok('1.5'), integerInvalidMessage);
      expect(ok('+5'), integerInvalidMessage);
      expect(ok('--5'), integerInvalidMessage);
      expect(ok('5-'), integerInvalidMessage);
      expect(ok('1e3'), integerInvalidMessage);
    });

    test('enum and boolean values must be declared', () {
      final e = _enum('r', 'R');
      expect(parseSettingInput(e, 'uk'), isA<SettingInputValid>());
      expect(parseSettingInput(e, 'fr'), isA<SettingInputInvalid>());
      expect(validateSettingValue(e, 3), isA<SettingInputInvalid>());
      expect(validateSettingValue(_bool('b', 'B'), true), isNotNull);
      expect(
        validateSettingValue(_bool('b', 'B'), 'true'),
        isA<SettingInputInvalid>(),
      );
      expect(validateSettingValue(num, '5'), isA<SettingInputInvalid>());
    });

    test('resolve: stored fitting value, default, stale and undeclared', () {
      final e = _enum('r', 'R');
      expect(resolveSetting(e, {}).value, 'us');
      expect(resolveSetting(e, {}).modified, isFalse);
      expect(resolveSetting(e, {'r': 'uk'}).value, 'uk');
      expect(resolveSetting(e, {'r': 'uk'}).modified, isTrue);
      expect(resolveSetting(e, {'r': 'us'}).modified, isFalse);
      // The option was removed by a plugin update.
      expect(resolveSetting(e, {'r': 'fr'}).value, 'us');
      expect(resolveSetting(e, {'r': 'fr'}).modified, isFalse);
      // The type changed.
      expect(resolveSetting(num, {'n': 'x'}).value, 5);
      expect(resolveSetting(num, {'n': 1.5}).value, 5);
      expect(resolveSetting(num, {'other': 1}).value, 5);
    });
  });

  group('section', () {
    testWidgets('is absent when the manifest declares no settings', (
      tester,
    ) async {
      // The settings port is not overridden: it would throw if read.
      final host = _Host(
        const PluginInstallInfo(
          pluginId: 'a',
          name: 'Mock Store',
          version: '1.0.0',
          trust: PluginTrust.firstParty,
          publisher: 'Acme',
          capabilities: {PluginCapability.search},
        ),
        const PluginEnabled(),
      );
      await pumpGolpoApp(
        tester,
        location: pluginDetailLocation('a'),
        overrides: [pluginHostPortProvider.overrideWithValue(host)],
      );
      expect(find.byKey(settingsSectionKey), findsNothing);
      expect(_heading(), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a secret setting gets the secret row, never an ordinary one', (
      tester,
    ) async {
      final secret = SettingField(
        key: 'torboxApiKey',
        label: 'TorBox key',
        type: SettingType.secret,
        defaultValue: '',
      );
      await _open(tester, settings: [secret]);
      expect(find.byKey(settingsSectionKey), findsOneWidget);
      expect(find.byKey(settingValueKey('torboxApiKey')), findsNothing);
      expect(find.byKey(settingControlKey('torboxApiKey')), findsNothing);
      expect(find.text('Not set'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('one row per setting in manifest order, defaults shown', (
      tester,
    ) async {
      await _open(tester);
      expect(_heading(), findsOneWidget);
      final order = [
        for (final k in ['region', 'adult', 'nickname', 'pageSize'])
          (k, tester.getTopLeft(find.byKey(settingRowKey(k))).dy),
      ];
      for (final k in ['region', 'nickname', 'pageSize']) {
        await _show(tester, k);
      }
      expect(_value(tester, 'region'), 'United States');
      expect(_value(tester, 'nickname'), 'reader');
      expect(_value(tester, 'pageSize'), '20');
      expect(
        tester.widget<Switch>(_control('adult')).value,
        isFalse,
        reason: 'the boolean default',
      );
      expect(order.map((e) => e.$1), [
        'region',
        'adult',
        'nickname',
        'pageSize',
      ]);
      expect(
        order.map((e) => e.$2).toList(),
        orderedEquals([...order.map((e) => e.$2)]..sort()),
      );
      expect(find.byKey(settingResetKey('region')), findsNothing);
    });

    testWidgets('shows stored values and a reset action only for them', (
      tester,
    ) async {
      await _open(
        tester,
        stored: {'region': 'de', 'adult': true, 'pageSize': 20},
      );
      expect(_value(tester, 'region'), 'Germany');
      expect(find.byKey(settingResetKey('region')), findsOneWidget);
      expect(tester.widget<Switch>(_control('adult')).value, isTrue);
      expect(find.byKey(settingResetKey('adult')), findsOneWidget);
      await _show(tester, 'pageSize');
      expect(
        find.byKey(settingResetKey('pageSize')),
        findsNothing,
        reason: 'a stored value equal to the default has nothing to reset',
      );
    });

    testWidgets('a failing read shows an error with a working retry', (
      tester,
    ) async {
      final store = _Store()..readThrows = StateError('db');
      await _open(tester, store: store);
      await _scrollTo(tester, find.byKey(settingsErrorKey));
      expect(find.text(settingsLoadErrorTitle), findsOneWidget);
      store.readThrows = null;
      await tester.tap(find.byKey(settingsRetryKey));
      await tester.pumpAndSettle();
      expect(find.byKey(settingsErrorKey), findsNothing);
      expect(find.byKey(settingRowKey('region')), findsOneWidget);
    });

    testWidgets(
      'a port whose host could not start shows the error, not a crash',
      (tester) async {
        final host = _Host(
          PluginInstallInfo(
            pluginId: 'a',
            name: 'Mock Store',
            version: '1.0.0',
            trust: PluginTrust.firstParty,
            publisher: 'Acme',
            capabilities: const {PluginCapability.search},
            settings: _all,
          ),
          const PluginEnabled(),
        );
        await pumpGolpoApp(
          tester,
          location: pluginDetailLocation('a'),
          overrides: [
            pluginHostPortProvider.overrideWithValue(host),
            pluginHostProvider.overrideWith(
              (ref) async => const PluginHostUnavailable('No keys'),
            ),
          ],
        );
        await _scrollTo(tester, find.byKey(settingsErrorKey));
        expect(find.byKey(settingsErrorKey), findsOneWidget);
      },
    );
  });

  group('boolean', () {
    testWidgets('a switch saves at once and can be reset', (tester) async {
      final store = await _open(tester);
      await _show(tester, 'adult');
      await tester.tap(_control('adult'));
      await tester.pumpAndSettle();
      expect(store.writes, [('adult', true)]);
      expect(tester.widget<Switch>(_control('adult')).value, isTrue);
      expect(find.byKey(settingResetKey('adult')), findsOneWidget);
      await tester.tap(find.byKey(settingResetKey('adult')));
      await tester.pumpAndSettle();
      expect(store.resets, ['adult']);
      expect(tester.widget<Switch>(_control('adult')).value, isFalse);
      expect(find.byKey(settingResetKey('adult')), findsNothing);
    });

    testWidgets('shows the new value and progress while saving', (
      tester,
    ) async {
      final store = _Store()..writeGate = Completer<void>();
      await _open(tester, store: store);
      await _show(tester, 'adult');
      await tester.tap(_control('adult'));
      await tester.pump();
      expect(find.byKey(settingBusyKey('adult')), findsOneWidget);
      store.writeGate!.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(settingBusyKey('adult')), findsNothing);
      expect(tester.widget<Switch>(_control('adult')).value, isTrue);
    });

    testWidgets('a failed write restores the value and says so', (
      tester,
    ) async {
      final store = _Store()..writeThrows = StateError('disk');
      await _open(tester, store: store);
      await _show(tester, 'adult');
      await tester.tap(_control('adult'));
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(_control('adult')).value, isFalse);
      expect(
        tester.widget<Text>(find.byKey(settingErrorKey('adult'))).data,
        settingSaveFailedText('Show adult titles'),
      );
      // The next successful edit clears the message.
      store.writeThrows = null;
      await tester.tap(_control('adult'));
      await tester.pumpAndSettle();
      expect(find.byKey(settingErrorKey('adult')), findsNothing);
    });
  });

  group('enum', () {
    testWidgets('picker lists the declared labels and saves the choice', (
      tester,
    ) async {
      final store = await _open(tester, stored: {'region': 'de'});
      await tester.tap(_control('region'));
      await tester.pumpAndSettle();
      expect(find.byKey(settingsPickerKey), findsOneWidget);
      for (final label in ['United States', 'United Kingdom', 'Germany']) {
        expect(
          find.descendant(
            of: find.byKey(settingsPickerKey),
            matching: find.text(label),
          ),
          findsOneWidget,
        );
      }
      await tester.tap(find.byKey(settingOptionKey('uk')));
      await tester.pumpAndSettle();
      expect(find.byKey(settingsPickerKey), findsNothing);
      expect(store.writes, [('region', 'uk')]);
      expect(_value(tester, 'region'), 'United Kingdom');
    });

    testWidgets('choosing the current option or dismissing saves nothing', (
      tester,
    ) async {
      final store = await _open(tester, stored: {'region': 'de'});
      await tester.tap(_control('region'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(settingOptionKey('de')));
      await tester.pumpAndSettle();
      await tester.tap(_control('region'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(store.writes, isEmpty);
    });

    testWidgets('options are radio items, the current one checked', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _open(tester, stored: {'region': 'de'});
      await tester.tap(_control('region'));
      await tester.pumpAndSettle();
      SemanticsData data(String v) => tester
          .getSemantics(find.byKey(settingOptionKey(v)))
          .getSemanticsData();
      expect(data('de').flagsCollection.isChecked, CheckedState.isTrue);
      expect(data('us').flagsCollection.isChecked, CheckedState.isFalse);
      expect(data('us').flagsCollection.isInMutuallyExclusiveGroup, isTrue);
      expect(data('uk').label, 'United Kingdom');
      handle.dispose();
    });

    testWidgets('a failed write keeps the previous option', (tester) async {
      final store = _Store({'region': 'de'})..writeThrows = StateError('x');
      await _open(tester, store: store);
      await tester.tap(_control('region'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(settingOptionKey('uk')));
      await tester.pumpAndSettle();
      expect(_value(tester, 'region'), 'Germany');
      expect(find.byKey(settingErrorKey('region')), findsOneWidget);
    });

    testWidgets('a value the store rejects shows the reason', (tester) async {
      final store = _Store()..writeStatus = SettingWriteStatus.rejected;
      await _open(tester, store: store);
      await tester.tap(_control('region'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(settingOptionKey('uk')));
      await tester.pumpAndSettle();
      expect(_value(tester, 'region'), 'United States');
      expect(
        tester.widget<Text>(find.byKey(settingErrorKey('region'))).data,
        valueInvalidMessage,
      );
    });
  });

  group('string', () {
    testWidgets('opens an editor with the current value and saves on Save', (
      tester,
    ) async {
      final store = await _open(tester);
      await _show(tester, 'nickname');
      await tester.tap(_control('nickname'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(settingsEditorFieldKey))
            .controller!
            .text,
        'reader',
      );
      await tester.enterText(find.byKey(settingsEditorFieldKey), 'Ada');
      expect(store.writes, isEmpty, reason: 'nothing is saved while typing');
      await _saveEditor(tester);
      expect(store.writes, [('nickname', 'Ada')]);
      expect(_value(tester, 'nickname'), 'Ada');
    });

    testWidgets('the keyboard action submits', (tester) async {
      final store = await _open(tester);
      await _editText(tester, 'nickname', 'Bo');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(store.writes, [('nickname', 'Bo')]);
    });

    testWidgets('Cancel and an unchanged value save nothing', (tester) async {
      final store = await _open(tester);
      await _editText(tester, 'nickname', 'changed');
      await tester.tap(find.byKey(settingsEditorCancelKey));
      await tester.pumpAndSettle();
      await _editText(tester, 'nickname', 'reader');
      await _saveEditor(tester);
      expect(store.writes, isEmpty);
      expect(_value(tester, 'nickname'), 'reader');
    });

    testWidgets('500 characters are accepted, 501 refused', (tester) async {
      final store = await _open(tester);
      await _editText(tester, 'nickname', _repeat('a', 501));
      expect(find.text(stringTooLongMessage), findsOneWidget);
      await _saveEditor(tester);
      expect(find.byKey(settingsEditorFieldKey), findsOneWidget);
      expect(store.writes, isEmpty);
      await tester.enterText(
        find.byKey(settingsEditorFieldKey),
        _repeat('a', 500),
      );
      await tester.pump();
      expect(find.text(stringTooLongMessage), findsNothing);
      await _saveEditor(tester);
      expect(store.writes.single.$2, _repeat('a', 500));
    });

    testWidgets('length counts code points: 500 emoji fit, 501 do not', (
      tester,
    ) async {
      final store = await _open(tester);
      await _editText(tester, 'nickname', _repeat('\u{1F600}', 500));
      expect(find.text(stringTooLongMessage), findsNothing);
      await _saveEditor(tester);
      expect(store.writes.length, 1);
      await _editText(tester, 'nickname', _repeat('\u{1F600}', 501));
      expect(find.text(stringTooLongMessage), findsOneWidget);
      await _saveEditor(tester);
      expect(store.writes.length, 1);
    });

    testWidgets('an empty string is a valid value and shows as Empty', (
      tester,
    ) async {
      final store = await _open(tester);
      await _editText(tester, 'nickname', '');
      await _saveEditor(tester);
      expect(store.writes, [('nickname', '')]);
      expect(_value(tester, 'nickname'), settingEmptyValue);
    });

    testWidgets('reset returns to the default', (tester) async {
      final store = await _open(tester, stored: {'nickname': 'Ada'});
      await _show(tester, 'nickname');
      await tester.tap(find.byKey(settingResetKey('nickname')));
      await tester.pumpAndSettle();
      expect(store.resets, ['nickname']);
      expect(_value(tester, 'nickname'), 'reader');
    });

    testWidgets('a failed reset keeps the value and says so', (tester) async {
      final store = _Store({'nickname': 'Ada'})..writeThrows = StateError('x');
      await _open(tester, store: store);
      await _show(tester, 'nickname');
      await tester.tap(find.byKey(settingResetKey('nickname')));
      await tester.pumpAndSettle();
      expect(_value(tester, 'nickname'), 'Ada');
      expect(
        tester.widget<Text>(find.byKey(settingErrorKey('nickname'))).data,
        settingResetFailedText('Nickname'),
      );
    });

    testWidgets('a failed save restores the previous value', (tester) async {
      final store = _Store({'nickname': 'Ada'})..writeThrows = StateError('x');
      await _open(tester, store: store);
      await _editText(tester, 'nickname', 'Zed');
      await _saveEditor(tester);
      expect(_value(tester, 'nickname'), 'Ada');
      expect(find.byKey(settingErrorKey('nickname')), findsOneWidget);
    });

    testWidgets('long values are cut in the row but spoken in full', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final long = _repeat('word ', 80);
      await _open(tester, stored: {'nickname': long});
      await _show(tester, 'nickname');
      expect(
        tester.widget<Text>(find.byKey(settingValueKey('nickname'))).maxLines,
        3,
      );
      expect(tester.getSemantics(_control('nickname')).label, contains(long));
      expect(tester.takeException(), isNull);
      handle.dispose();
    });
  });

  group('integer', () {
    testWidgets('saves a number, including a negative one', (tester) async {
      final store = await _open(tester);
      await _editText(tester, 'pageSize', '35');
      await _saveEditor(tester);
      await _editText(tester, 'pageSize', '-4');
      await _saveEditor(tester);
      expect(store.writes, [('pageSize', 35), ('pageSize', -4)]);
      expect(_value(tester, 'pageSize'), '-4');
    });

    testWidgets('the limits of the safe range', (tester) async {
      final store = await _open(tester);
      await _editText(tester, 'pageSize', '9007199254740991');
      await _saveEditor(tester);
      expect(store.writes.last.$2, 9007199254740991);
      await _editText(tester, 'pageSize', '9007199254740992');
      expect(find.text(integerOutOfRangeMessage), findsOneWidget);
      await _saveEditor(tester);
      expect(store.writes.length, 1);
      await tester.enterText(
        find.byKey(settingsEditorFieldKey),
        '-9007199254740992',
      );
      await _saveEditor(tester);
      expect(store.writes.length, 1);
      expect(find.text(integerOutOfRangeMessage), findsOneWidget);
    });

    testWidgets('letters are not accepted into the field', (tester) async {
      final store = await _open(tester);
      await _editText(tester, 'pageSize', 'abc');
      expect(
        tester
            .widget<TextField>(find.byKey(settingsEditorFieldKey))
            .controller!
            .text,
        isEmpty,
      );
      await _saveEditor(tester);
      expect(find.text(integerInvalidMessage), findsOneWidget);
      expect(store.writes, isEmpty);
    });

    testWidgets('empty input is an error, not a reset', (tester) async {
      final store = await _open(tester, stored: {'pageSize': 7});
      await _editText(tester, 'pageSize', '');
      await _saveEditor(tester);
      expect(find.text(integerInvalidMessage), findsOneWidget);
      expect(store.writes, isEmpty);
      expect(store.resets, isEmpty);
    });

    testWidgets('misplaced minus signs are refused', (tester) async {
      final store = await _open(tester);
      await _editText(tester, 'pageSize', '1-2');
      expect(find.text(integerInvalidMessage), findsOneWidget);
      await _saveEditor(tester);
      expect(store.writes, isEmpty);
    });

    testWidgets('the editor uses a number keyboard', (tester) async {
      await _open(tester);
      await _editText(tester, 'pageSize', '1');
      final field = tester.widget<TextField>(
        find.byKey(settingsEditorFieldKey),
      );
      expect(field.keyboardType.index, TextInputType.number.index);
    });
  });

  group('stale and live values', () {
    testWidgets('values that no longer fit the schema show the default', (
      tester,
    ) async {
      await _open(
        tester,
        stored: {
          'region': 'fr',
          'adult': 'yes',
          'nickname': 3,
          'pageSize': 'many',
          'gone': 'x',
        },
      );
      expect(_value(tester, 'region'), 'United States');
      expect(tester.widget<Switch>(_control('adult')).value, isFalse);
      await _show(tester, 'nickname');
      expect(_value(tester, 'nickname'), 'reader');
      expect(_value(tester, 'pageSize'), '20');
      expect(find.byKey(settingResetKey('region')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a change reported by the store updates the rows', (
      tester,
    ) async {
      final store = await _open(tester);
      store.values['region'] = 'uk';
      store.values['adult'] = true;
      store.changes.add(null);
      await tester.pumpAndSettle();
      expect(_value(tester, 'region'), 'United Kingdom');
      expect(tester.widget<Switch>(_control('adult')).value, isTrue);
    });
  });

  group('disabled states', () {
    testWidgets('a locked plugin cannot be edited and says why', (
      tester,
    ) async {
      final store = await _open(
        tester,
        stored: {'region': 'de'},
        state: PluginLocked(
          PluginLock(
            pluginId: 'a',
            scope: RevocationScope.package,
            subject: '1' * 64,
            reason: 'bad',
          ),
        ),
      );
      expect(find.text(settingsLockedNote), findsOneWidget);
      expect(tester.widget<Switch>(_control('adult')).onChanged, isNull);
      await tester.tap(_control('region'));
      await tester.pumpAndSettle();
      expect(find.byKey(settingsPickerKey), findsNothing);
      expect(find.byKey(settingResetKey('region')), findsNothing);
      expect(_value(tester, 'region'), 'Germany');
      expect(store.writes, isEmpty);
    });

    testWidgets('a damaged plugin cannot be edited and says why', (
      tester,
    ) async {
      await _open(tester, state: const PluginInstallDamaged('hash'));
      expect(find.text(settingsDamagedNote), findsOneWidget);
      expect(tester.widget<Switch>(_control('adult')).onChanged, isNull);
    });

    testWidgets('a disabled plugin stays editable', (tester) async {
      final store = await _open(tester, state: const PluginDisabledByUser());
      expect(find.byKey(settingsNoteKey), findsNothing);
      await _show(tester, 'adult');
      await tester.tap(_control('adult'));
      await tester.pumpAndSettle();
      expect(store.writes, [('adult', true)]);
    });

    testWidgets('the rule', (tester) async {
      expect(settingsEditable(const PluginUiEnabled()), isTrue);
      expect(settingsEditable(const PluginUiDisabled()), isTrue);
      expect(settingsEditable(const PluginUiRevocationUnverified()), isTrue);
      expect(
        settingsEditable(const PluginUiNeedsUpdate(PluginUpdateNeed.updateApp)),
        isTrue,
      );
      expect(settingsEditable(const PluginUiDamaged('x')), isFalse);
      expect(
        settingsEditable(const PluginUiLocked(reason: 'r', message: 'm')),
        isFalse,
      );
    });
  });

  group('plain text', () {
    testWidgets('labels and option labels are never interpreted', (
      tester,
    ) async {
      const markup = '<b>Bold</b> **x** [l](http://e.test) &amp;';
      await _open(
        tester,
        settings: [
          _string('a', markup, markup),
          SettingField(
            key: 'e',
            label: markup,
            type: SettingType.enumeration,
            defaultValue: 'v',
            options: const [SettingOption(value: 'v', label: markup)],
          ),
        ],
      );
      await _show(tester, 'a');
      expect(
        tester.widget<Text>(find.byKey(settingLabelKey('a'))).data,
        markup,
      );
      expect(_value(tester, 'a'), markup);
      expect(_value(tester, 'e'), markup);
      expect(find.byType(RichText).evaluate().isNotEmpty, isTrue);
      expect(find.textContaining('<b>'), findsWidgets);
    });

    testWidgets('long labels wrap without overflow', (tester) async {
      useDevice(tester, phone, textScale: 2);
      await _open(
        tester,
        settings: [
          _bool('b', _repeat('Wide label ', 4).trim()),
          _enum('e', _repeat('Another wide label ', 2).trim()),
        ],
      );
      await _show(tester, 'e');
      expect(tester.takeException(), isNull);
    });
  });

  group('many settings and layouts', () {
    final many = [
      for (var i = 0; i < ManifestLimits.maxSettings; i++)
        switch (i % 4) {
          0 => _bool('k$i', 'Setting number $i'),
          1 => _string('k$i', 'Setting number $i'),
          2 => _int('k$i', 'Setting number $i'),
          _ => _enum('k$i', 'Setting number $i'),
        },
    ];

    for (final (name, model, landscape, scale) in [
      ('phone', phone, false, 1.0),
      ('phone landscape', phone, true, 1.0),
      ('phone large text', phone, false, 2.0),
      ('tablet', tablet, false, 1.0),
      ('tablet landscape', tablet, true, 1.0),
    ]) {
      testWidgets('the maximum count scrolls without overflow on $name', (
        tester,
      ) async {
        useDevice(tester, model, landscape: landscape, textScale: scale);
        await _open(tester, settings: many);
        for (final field in many) {
          await _show(tester, field.key);
          expect(tester.takeException(), isNull, reason: field.key);
        }
        expect(many.length, 30);
        final right = tester.getTopRight(find.byKey(settingsSectionKey)).dx;
        expect(right, lessThanOrEqualTo(device.size.width));
      });
    }

    for (final brightness in ['light', 'dark']) {
      testWidgets('renders in the $brightness theme', (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = Brightness
            .values
            .firstWhere((b) => b.name == brightness);
        await _open(tester, stored: {'adult': true, 'region': 'uk'});
        await _show(tester, 'region');
        expect(tester.takeException(), isNull);
        expect(find.byKey(settingResetKey('region')), findsOneWidget);
      });
    }
  });

  group('accessibility', () {
    testWidgets('rows announce their label and value, switches as toggles', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _open(tester, stored: {'region': 'uk', 'nickname': 'Ada'});
      final region = tester.getSemantics(_control('region'));
      expect(region.label, 'Region, United Kingdom');
      expect(region.hint, settingOptionsHint);
      expect(region.getSemanticsData().flagsCollection.isButton, isTrue);
      final adult = tester.getSemantics(_control('adult'));
      expect(adult.label, 'Show adult titles');
      expect(
        adult.getSemanticsData().flagsCollection.isToggled,
        Tristate.isFalse,
      );
      await _show(tester, 'nickname');
      expect(tester.getSemantics(_control('nickname')).label, 'Nickname, Ada');
      expect(tester.getSemantics(_control('nickname')).hint, settingTapHint);
      await _show(tester, 'pageSize');
      expect(
        tester.getSemantics(_control('pageSize')).label,
        'Page size, 20, default',
      );
      handle.dispose();
    });

    testWidgets('the section heading is a heading', (tester) async {
      final handle = tester.ensureSemantics();
      await _open(tester);
      expect(
        tester
            .getSemantics(_heading())
            .getSemanticsData()
            .flagsCollection
            .isHeader,
        isTrue,
      );
      handle.dispose();
    });

    testWidgets('errors are live regions next to the field', (tester) async {
      final handle = tester.ensureSemantics();
      await _open(tester);
      await _editText(tester, 'pageSize', '');
      await _saveEditor(tester);
      final node = tester.getSemantics(find.byKey(settingsEditorErrorKey));
      expect(node.label, integerInvalidMessage);
      var live = false;
      node.visitChildren((_) => true);
      SemanticsNode? n = node;
      while (n != null) {
        if (n.getSemanticsData().flagsCollection.isLiveRegion) live = true;
        n = n.parent;
      }
      expect(live, isTrue);
      handle.dispose();
    });

    testWidgets('a failed save is announced as a live region', (tester) async {
      final handle = tester.ensureSemantics();
      final store = _Store()..writeThrows = StateError('x');
      await _open(tester, store: store);
      await _show(tester, 'adult');
      await tester.tap(_control('adult'));
      await tester.pumpAndSettle();
      SemanticsNode? n = tester.getSemantics(
        find.byKey(settingErrorKey('adult')),
      );
      var live = false;
      while (n != null) {
        if (n.getSemanticsData().flagsCollection.isLiveRegion) live = true;
        n = n.parent;
      }
      expect(live, isTrue);
      handle.dispose();
    });

    testWidgets('targets are at least 48 by 48 at large text', (tester) async {
      useDevice(tester, phone, textScale: 2);
      await _open(tester, stored: {'region': 'uk', 'nickname': 'Ada'});
      for (final k in ['region', 'adult', 'nickname', 'pageSize']) {
        await _show(tester, k);
        final size = tester.getSize(_control(k));
        expect(size.height, greaterThanOrEqualTo(48), reason: k);
        expect(size.width, greaterThanOrEqualTo(48), reason: k);
      }
      final reset = tester.getSize(find.byKey(settingResetKey('region')));
      expect(reset.height, greaterThanOrEqualTo(48));
      expect(reset.width, greaterThanOrEqualTo(48));
    });

    testWidgets('reset reads "Reset <label> to default"', (tester) async {
      final handle = tester.ensureSemantics();
      await _open(tester, stored: {'region': 'uk'});
      final node = tester.getSemantics(find.byKey(settingResetKey('region')));
      expect(node.label, 'Reset Region to default');
      expect(node.getSemanticsData().flagsCollection.isButton, isTrue);
      handle.dispose();
    });
  });
}
