// Notification tap routing (task 3.18 of add-search-and-downloads): the three
// fixed links, what is refused, cold and warm starts, and the
// "Notifications are off" hint.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/downloads/notification_routing.dart';
import 'package:golpo/features/downloads/notifications_off_hint.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/plugins/detail/plugin_account_card.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/sleep_timer_providers.dart';
import 'package:golpo/features/settings/notifications_controller.dart';
import 'package:golpo/platform/system_settings/system_settings_opener.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/notification_harness.dart';
import '../../support/plugin_ui_harness.dart';
import '../../support/shell_harness.dart';

final class _Launcher implements BookLauncher {
  final resumed = <String>[];

  @override
  Future<BookLaunchResult> open(String bookId) async => resume(bookId);

  @override
  Future<BookLaunchResult> resume(String bookId) async {
    resumed.add(bookId);
    return bookId == 'book-1'
        ? BookLaunchResult.opened
        : BookLaunchResult.notFound;
  }

  @override
  Future<void> unload(String bookId) async {}
}

final class _Accounts implements PluginAccountLauncher {
  final signIns = <String>[];

  @override
  Future<void> signIn(String pluginId) async => signIns.add(pluginId);

  @override
  Future<void> signOut(String pluginId) async {}
}

final class _Settings implements SystemSettingsOpener {
  int opened = 0;

  @override
  Future<bool> openAppSettings() async {
    opened++;
    return true;
  }
}

String _where(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(Navigator).first))
        .routerDelegate
        .currentConfiguration
        .uri
        .toString();

void main() {
  group('parsing', () {
    test('accepts exactly the three shapes', () {
      expect(parseNotificationLink('/downloads'), isA<OpenDownloadsLink>());
      final sign = parseNotificationLink('/plugins/org.example.store/sign-in');
      expect((sign! as SignInLink).pluginId, 'org.example.store');
      final play = parseNotificationLink('/player/3f2a-b1');
      expect((play! as PlayBookLink).bookId, '3f2a-b1');
      expect(
        parseNotificationLink(signInNotificationLink('mock-store')),
        isA<SignInLink>(),
      );
      expect(
        parseNotificationLink(playNotificationLink('b')),
        isA<PlayBookLink>(),
      );
    });

    test('refuses everything else', () {
      for (final bad in <String?>[
        null,
        '',
        'downloads',
        '/downloads/',
        '/downloads?x=1',
        '/downloads#x',
        '//evil.example/downloads',
        'https://evil.example/downloads',
        'javascript:alert(1)',
        'golpo://downloads',
        '/settings',
        '/plugins/x/sign-in/extra',
        '/plugins//sign-in',
        '/plugins/../sign-in',
        '/plugins/./sign-in',
        '/plugins/a%2Fb/sign-in',
        '/plugins/a b/sign-in',
        '/plugins/a?x/sign-in',
        '/plugins/x/sign-out',
        '/plugins/x',
        '/player',
        '/player/',
        '/player/a/b',
        '/player/..',
        '/player/a\nb',
        '/player/${'a' * 129}',
        '/player/${'a' * 400}',
      ]) {
        expect(parseNotificationLink(bad), isNull, reason: '$bad');
      }
    });

    test('a button id wins over the payload, a non-link id falls back', () {
      const both = LocalNotificationTap(
        payload: '/downloads',
        actionId: '/plugins/p/sign-in',
      );
      expect(linkOfTap(both), isA<SignInLink>());
      const odd = LocalNotificationTap(
        payload: '/downloads',
        actionId: 'something-else',
      );
      expect(linkOfTap(odd), isA<OpenDownloadsLink>());
      expect(linkOfTap(const LocalNotificationTap()), isNull);
    });
  });

  group('routing', () {
    late _Launcher launcher;
    late _Accounts accounts;
    late PluginScenario scenario;

    setUp(() {
      launcher = _Launcher();
      accounts = _Accounts();
      scenario = PluginScenario()..plugin('Mock Store');
    });

    Future<void> start(
      WidgetTester tester, {
      String location = AppRoutes.library,
    }) => pumpGolpoApp(
      tester,
      location: location,
      overrides: [
        ...scenario.overrides(),
        bookLauncherProvider.overrideWithValue(launcher),
        pluginAccountLauncherProvider.overrideWithValue(accounts),
      ],
    );

    Future<void> tapNotification(
      WidgetTester tester, {
      String? payload,
      String? actionId,
    }) async {
      testNotifier.tap(payload: payload, actionId: actionId);
      await tester.pumpAndSettle();
    }

    testWidgets('the body of an attention notification opens Downloads', (
      tester,
    ) async {
      await start(tester);
      await tapNotification(tester, payload: '/downloads');
      expect(_where(tester), AppRoutes.downloads);
    });

    testWidgets('Sign in opens that plugin and its sign-in, nothing else', (
      tester,
    ) async {
      await start(tester, location: AppRoutes.downloads);
      await tapNotification(
        tester,
        payload: '/downloads',
        actionId: '/plugins/mock-store/sign-in',
      );
      expect(_where(tester), pluginDetailLocation('mock-store'));
      expect(accounts.signIns, ['mock-store']);
      expect(launcher.resumed, isEmpty);
    });

    testWidgets('Sign in for a plugin already signed in only opens it', (
      tester,
    ) async {
      scenario.plugin('Mock Store').account = PluginAccountSnapshot(
        state: PluginAccountState.signedIn,
        summary: const PluginAccountSummary(
          signedIn: true,
          displayName: 'Reader',
        ),
        updatedAt: DateTime.utc(2026, 12, 10),
      );
      await start(tester);
      await tapNotification(tester, actionId: '/plugins/mock-store/sign-in');
      expect(_where(tester), pluginDetailLocation('mock-store'));
      expect(accounts.signIns, isEmpty);
    });

    testWidgets('back from the sign-in screen goes to the plugin list', (
      tester,
    ) async {
      await start(tester, location: AppRoutes.downloads);
      await tapNotification(tester, actionId: '/plugins/mock-store/sign-in');
      GoRouter.of(tester.element(find.byType(Navigator).first)).pop();
      await tester.pumpAndSettle();
      expect(_where(tester), pluginsLocation);
    });

    testWidgets('the same sign-in link twice stays on the screen', (
      tester,
    ) async {
      await start(tester);
      await tapNotification(tester, actionId: '/plugins/mock-store/sign-in');
      await tapNotification(tester, actionId: '/plugins/mock-store/sign-in');
      expect(_where(tester), pluginDetailLocation('mock-store'));
    });

    testWidgets('an unknown plugin lands on Downloads, starts nothing', (
      tester,
    ) async {
      await start(tester);
      await tapNotification(tester, actionId: '/plugins/nobody/sign-in');
      expect(_where(tester), AppRoutes.downloads);
      expect(accounts.signIns, isEmpty);
      expect(find.textContaining('nobody'), findsNothing);
    });

    testWidgets('Play plays the book and opens the player; back returns', (
      tester,
    ) async {
      await start(tester, location: AppRoutes.downloads);
      await tapNotification(tester, payload: '/player/book-1');
      expect(launcher.resumed, ['book-1']);
      expect(find.byType(FullScreenPlayer), findsOneWidget);
      GoRouter.of(tester.element(find.byType(Navigator).first)).pop();
      await tester.pumpAndSettle();
      expect(_where(tester), AppRoutes.downloads);
    });

    testWidgets('Play with the player already open does not stack another', (
      tester,
    ) async {
      await start(tester);
      await tapNotification(tester, payload: '/player/book-1');
      await tapNotification(tester, payload: '/player/book-1');
      GoRouter.of(tester.element(find.byType(Navigator).first)).pop();
      await tester.pumpAndSettle();
      expect(_where(tester), AppRoutes.library);
    });

    testWidgets('an unknown book lands on Downloads without the id', (
      tester,
    ) async {
      await start(tester);
      await tapNotification(tester, payload: '/player/ghost');
      expect(_where(tester), AppRoutes.downloads);
      expect(find.textContaining('ghost'), findsNothing);
    });

    testWidgets('hostile links land on Downloads and open nothing', (
      tester,
    ) async {
      await start(tester, location: AppRoutes.settings);
      for (final bad in [
        'https://evil.example/',
        '/settings/plugins',
        '/plugins/a%2F..%2Fb/sign-in',
        '/player/../../x',
      ]) {
        await start(tester, location: AppRoutes.settings);
        await tapNotification(tester, payload: bad);
        expect(_where(tester), AppRoutes.downloads, reason: bad);
      }
      expect(accounts.signIns, isEmpty);
      expect(launcher.resumed, isEmpty);
    });

    testWidgets('cold start: the tap that launched the app is routed', (
      tester,
    ) async {
      testNotifier.launch = const LocalNotificationTap(
        actionId: '/plugins/mock-store/sign-in',
      );
      await start(tester);
      expect(testNotifier.launchReads, 1);
      expect(_where(tester), pluginDetailLocation('mock-store'));
      expect(accounts.signIns, ['mock-store']);
    });

    testWidgets('cold start without a tap stays where it started', (
      tester,
    ) async {
      await start(tester);
      expect(_where(tester), AppRoutes.library);
    });
  });

  group('Notifications are off', () {
    Future<void> openDownloads(
      WidgetTester tester, {
      required bool blocked,
      _Settings? settings,
    }) async {
      testNotifier.current = blocked
          ? NotificationPermissionStatus.denied
          : NotificationPermissionStatus.granted;
      await pumpGolpoApp(
        tester,
        location: AppRoutes.downloads,
        overrides: [
          notificationsSettingsProvider.overrideWith(
            () => _FixedSettings(blocked),
          ),
          if (settings != null)
            systemSettingsOpenerProvider.overrideWithValue(settings),
        ],
      );
    }

    testWidgets('shows one line with a link when the system blocks them', (
      tester,
    ) async {
      final settings = _Settings();
      await openDownloads(tester, blocked: true, settings: settings);
      expect(find.byKey(notificationsOffHintKey), findsOneWidget);
      expect(find.text('Notifications are off.'), findsOneWidget);
      await tester.tap(find.byKey(notificationsOffLinkKey));
      await tester.pump();
      expect(settings.opened, 1);
    });

    testWidgets('is absent when notifications are allowed', (tester) async {
      await openDownloads(tester, blocked: false);
      expect(find.byKey(notificationsOffHintKey), findsNothing);
    });
  });

  group('the settings opener', () {
    test(
      'opens Android through its method and iOS by the fixed address',
      () async {
        var android = 0;
        final launched = <Uri>[];
        PlatformSystemSettingsOpener on(TargetPlatform p) =>
            PlatformSystemSettingsOpener(
              openAndroid: () async => ++android > 0,
              launch: (u) async {
                launched.add(u);
                return true;
              },
              platform: p,
            );
        expect(await on(TargetPlatform.android).openAppSettings(), isTrue);
        expect(android, 1);
        expect(await on(TargetPlatform.iOS).openAppSettings(), isTrue);
        expect(launched.single.toString(), 'app-settings:');
        expect(await on(TargetPlatform.linux).openAppSettings(), isFalse);
        expect(launched, hasLength(1));
      },
    );

    test('a failing platform answers false, never throws', () async {
      final opener = PlatformSystemSettingsOpener(
        openAndroid: () async => throw StateError('x'),
        platform: TargetPlatform.android,
      );
      expect(await opener.openAppSettings(), isFalse);
    });
  });
}

final class _FixedSettings extends NotificationsSettingsController {
  _FixedSettings(this.blocked);

  final bool blocked;

  @override
  Future<NotificationsSettings> build() async =>
      NotificationsSettings(sleepTimer: true, blockedBySystem: blocked);
}
