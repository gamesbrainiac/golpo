// The sleep timer's two buttons (PLY-410): handled in the background, never
// navigating, never mistaken for a link.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/downloads/notification_routing.dart';
import 'package:golpo/platform/notifications/flutter_local_notifier.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/notification_harness.dart';
import '../../support/shell_harness.dart';

String _where(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(Navigator).first))
        .routerDelegate
        .currentConfiguration
        .uri
        .toString();

void main() {
  group('the buttons', () {
    test('a button that does not open the app is a background action', () {
      final background = androidActionOf(
        const LocalNotificationAction(
          id: sleepAddActionId,
          label: 'Add 10 min',
          opensApp: false,
        ),
      );
      expect(background.showsUserInterface, isFalse);
      expect(background.id, sleepAddActionId);
      expect(background.title, 'Add 10 min');
    });

    test('a button keeps opening the app by default (download buttons)', () {
      final opening = androidActionOf(
        const LocalNotificationAction(id: '/downloads', label: 'Open'),
      );
      expect(opening.showsUserInterface, isTrue);
    });

    test('neither id is a link, alone or with the body payload', () {
      for (final id in [sleepAddActionId, sleepOffActionId]) {
        expect(parseNotificationLink(id), isNull);
        expect(linkOfTap(LocalNotificationTap(actionId: id)), isNull);
        expect(
          linkOfTap(
            LocalNotificationTap(
              actionId: id,
              payload: sleepTimerNotificationPayload,
            ),
          ),
          isNull,
        );
        expect(
          handledOutsideRouting(LocalNotificationTap(actionId: id)),
          isTrue,
        );
      }
      expect(parseNotificationLink(sleepTimerNotificationPayload), isNull);
    });

    test('a download tap is still routed', () {
      expect(
        handledOutsideRouting(
          const LocalNotificationTap(
            payload: '/downloads',
            actionId: '/plugins/p/sign-in',
          ),
        ),
        isFalse,
      );
    });
  });

  group('the router', () {
    for (final id in [sleepAddActionId, sleepOffActionId]) {
      testWidgets('$id does not navigate, even in the background', (
        tester,
      ) async {
        await pumpGolpoApp(tester, location: AppRoutes.library);
        expect(_where(tester), AppRoutes.library);
        testNotifier.tap(actionId: id, inBackground: true);
        await tester.pumpAndSettle();
        expect(_where(tester), AppRoutes.library);
        testNotifier.tap(actionId: id, payload: sleepTimerNotificationPayload);
        await tester.pumpAndSettle();
        expect(_where(tester), AppRoutes.library);
      });
    }

    testWidgets('a tap on a download notification still opens Downloads', (
      tester,
    ) async {
      await pumpGolpoApp(tester, location: AppRoutes.library);
      testNotifier.tap(payload: '/downloads');
      await tester.pumpAndSettle();
      expect(_where(tester), AppRoutes.downloads);
    });
  });
}
