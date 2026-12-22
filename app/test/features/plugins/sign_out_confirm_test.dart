import 'dart:ui' show Offset, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_account_card.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/features/plugins/detail/plugin_sign_out_dialog.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
import 'package:golpo/features/plugins/providers/plugin_log_port.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../../support/device_fixtures.dart';
import '../../support/shell_harness.dart';
import 'plugin_detail_test.dart' show DetailHost;

final _now = DateTime.utc(2026, 12, 10, 12);

/// Records the sign-outs the card asks for.
class _Launcher implements PluginAccountLauncher {
  final signOuts = <String>[];
  @override
  Future<void> signIn(String pluginId) async {}
  @override
  Future<void> signOut(String pluginId) async => signOuts.add(pluginId);
}

final class _EmptyLogPort implements PluginLogPort {
  @override
  Stream<List<StoredPluginLog>> watchLog(String pluginId) =>
      Stream.value(const []);

  @override
  Future<List<StoredPluginLog>> exportLog(String pluginId) async => const [];
}

/// Opens the detail screen of a signed-in account plugin named [name].
Future<_Launcher> _open(
  WidgetTester tester, {
  String name = 'Mock Store',
}) async {
  final host = DetailHost();
  addTearDown(() async {
    await host.changes.close();
    await host.accountStream.close();
    await host.alertStream.close();
  });
  host
    ..put(
      'a',
      name: name,
      capabilities: {PluginCapability.search, PluginCapability.account},
      signIn: ['login.mockstore.test'],
    )
    ..signedIn('a');
  final launcher = _Launcher();
  await pumpGolpoApp(
    tester,
    location: pluginDetailLocation('a'),
    overrides: [
      pluginHostPortProvider.overrideWithValue(host),
      pluginLogPortProvider.overrideWithValue(_EmptyLogPort()),
      pluginDetailNowProvider.overrideWithValue(() => _now),
      pluginAccountLauncherProvider.overrideWithValue(launcher),
    ],
  );
  return launcher;
}

Future<void> _askSignOut(WidgetTester tester) async {
  await tester.tap(find.byKey(accountSignOutKey));
  await tester.pumpAndSettle();
  expect(find.byKey(signOutDialogKey), findsOneWidget);
}

void main() {
  testWidgets('confirming signs out exactly once', (tester) async {
    final launcher = await _open(tester);
    await _askSignOut(tester);
    await tester.tap(find.byKey(signOutConfirmKey));
    await tester.pumpAndSettle();
    expect(launcher.signOuts, ['a']);
    expect(find.byKey(signOutDialogKey), findsNothing);
  });

  testWidgets('cancel does not sign out and closes the question', (
    tester,
  ) async {
    final launcher = await _open(tester);
    await _askSignOut(tester);
    await tester.tap(find.byKey(signOutCancelKey));
    await tester.pumpAndSettle();
    expect(launcher.signOuts, isEmpty);
    expect(find.byKey(signOutDialogKey), findsNothing);
  });

  testWidgets('back does not sign out', (tester) async {
    final launcher = await _open(tester);
    await _askSignOut(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(launcher.signOuts, isEmpty);
    expect(find.byKey(signOutDialogKey), findsNothing);
  });

  testWidgets('tapping outside (dismiss) does not sign out', (tester) async {
    final launcher = await _open(tester);
    await _askSignOut(tester);
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(launcher.signOuts, isEmpty);
    expect(find.byKey(signOutDialogKey), findsNothing);
  });

  testWidgets('a double tap on Sign out signs out once', (tester) async {
    final launcher = await _open(tester);
    await _askSignOut(tester);
    await tester.tap(find.byKey(signOutConfirmKey));
    await tester.tap(find.byKey(signOutConfirmKey));
    await tester.pumpAndSettle();
    expect(launcher.signOuts, ['a']);
  });

  testWidgets('a double tap on Sign out in the card asks once', (tester) async {
    final launcher = await _open(tester);
    await tester.tap(find.byKey(accountSignOutKey));
    await tester.tap(find.byKey(accountSignOutKey));
    await tester.pumpAndSettle();
    expect(find.byKey(signOutDialogKey), findsOneWidget);
    await tester.tap(find.byKey(signOutConfirmKey));
    await tester.pumpAndSettle();
    expect(launcher.signOuts, ['a']);
  });

  testWidgets('the title names the plugin and Cancel is the focused action', (
    tester,
  ) async {
    await _open(tester, name: 'Mock Store');
    await _askSignOut(tester);
    expect(find.text('Sign out of Mock Store?'), findsOneWidget);
    expect(find.text(signOutDialogBody), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(signOutCancelKey),
        matching: find.text(signOutCancelLabel),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(signOutConfirmKey),
        matching: find.text(signOutLabel),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the plugin name is plain text, not interpreted', (tester) async {
    await _open(tester, name: '*Mock* _Store_');
    await _askSignOut(tester);
    expect(find.text('Sign out of *Mock* _Store_?'), findsOneWidget);
  });

  testWidgets('both actions are at least 44 points', (tester) async {
    await _open(tester);
    await _askSignOut(tester);
    for (final key in [signOutCancelKey, signOutConfirmKey]) {
      final box = tester.getSize(find.byKey(key));
      expect(box.height, greaterThanOrEqualTo(44), reason: '$key height');
      expect(box.width, greaterThanOrEqualTo(44), reason: '$key width');
    }
  });

  testWidgets('at 200% text size and 320 points wide nothing overflows', (
    tester,
  ) async {
    useDevice(tester, phone, textScale: 2, size: const Size(320, 640));
    addTearDown(() => useDevice(tester, phone));
    await _open(tester, name: 'A Very Long Plugin Name For The Store');
    await tester.dragUntilVisible(
      find.byKey(accountSignOutKey),
      find.byKey(detailListKey),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(accountSignOutKey));
    await _askSignOut(tester);
    expect(tester.takeException(), isNull);
    for (final key in [signOutCancelKey, signOutConfirmKey]) {
      await tester.ensureVisible(find.byKey(key));
      final box = tester.getSize(find.byKey(key));
      expect(box.height, greaterThanOrEqualTo(44), reason: '$key height');
    }
  });
}
