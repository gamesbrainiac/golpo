import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/player/player_navigation.dart';
import 'package:golpo/features/player/sleep_timer_providers.dart';
import 'package:golpo/features/plugins/detail/plugin_account_card.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';

// Notification tap routing (task 3.18 of add-search-and-downloads, design
// D16). A tap on a download notification, or on one of its buttons, comes
// back from the operating system as text. That text is untrusted input: it is
// matched against exactly five shapes and nothing else is ever navigated to,
// opened or launched.
//
//   /downloads                 the Downloads tab
//   /plugins/<id>/sign-in      the plugin's detail screen, then its sign-in
//   /plugins/<id>/settings     the plugin's detail screen (its settings), the
//                              Downloads tab's "Plugin settings" (task 3.29)
//   /library/storage           the library storage view, the Downloads tab's
//                              "Manage storage" (task 3.29)
//   /player/<bookId>           play that library book, open the player
//
// A button's id carries its link (a body tap carries it in the payload).

/// The Downloads tab link.
const String downloadsNotificationLink = '/downloads';

/// The link of the sign-in of [pluginId].
String signInNotificationLink(String pluginId) => '/plugins/$pluginId/sign-in';

/// The link of the settings of [pluginId] (its detail screen).
String pluginSettingsNotificationLink(String pluginId) =>
    '/plugins/$pluginId/settings';

/// The link of the library storage view ("Manage storage").
const String manageStorageNotificationLink = AppRoutes.libraryStorage;

/// The link that plays [bookId].
String playNotificationLink(String bookId) => '/player/$bookId';

/// What a notification link asks for.
sealed class NotificationLink {
  const NotificationLink();
}

/// Show the Downloads tab.
final class OpenDownloadsLink extends NotificationLink {
  const OpenDownloadsLink();
}

/// Open the sign-in of one plugin.
final class SignInLink extends NotificationLink {
  const SignInLink(this.pluginId);

  /// A well-formed id; whether such a plugin exists is checked at use.
  final String pluginId;
}

/// Open the settings (detail screen) of one plugin.
final class PluginSettingsLink extends NotificationLink {
  const PluginSettingsLink(this.pluginId);

  /// A well-formed id; whether such a plugin exists is checked at use.
  final String pluginId;
}

/// Open the library storage view.
final class ManageStorageLink extends NotificationLink {
  const ManageStorageLink();
}

/// Play one library book.
final class PlayBookLink extends NotificationLink {
  const PlayBookLink(this.bookId);

  /// A well-formed id; whether such a book exists is checked at use.
  final String bookId;
}

/// One id: letters, digits, dot, dash and underscore, at most 128 long,
/// starting with a letter or digit (so never `.` or `..`).
final RegExp _idPattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$');

/// Whether [id] is well formed for a link (an entry, book or plugin id).
bool isNotificationLinkId(String id) => _idPattern.hasMatch(id);

/// Reads [text] as a notification link: exactly one of the five shapes, or
/// null. No percent-decoding, query, fragment, scheme, host or extra segment
/// is accepted.
NotificationLink? parseNotificationLink(String? text) {
  if (text == null || text.length > 300) return null;
  if (text == downloadsNotificationLink) return const OpenDownloadsLink();
  if (text == manageStorageNotificationLink) return const ManageStorageLink();
  final parts = text.split('/');
  // A leading slash gives an empty first part.
  if (parts.length == 4 &&
      parts[0].isEmpty &&
      parts[1] == 'plugins' &&
      parts[3] == 'sign-in' &&
      _idPattern.hasMatch(parts[2])) {
    return SignInLink(parts[2]);
  }
  if (parts.length == 4 &&
      parts[0].isEmpty &&
      parts[1] == 'plugins' &&
      parts[3] == 'settings' &&
      _idPattern.hasMatch(parts[2])) {
    return PluginSettingsLink(parts[2]);
  }
  if (parts.length == 3 &&
      parts[0].isEmpty &&
      parts[1] == 'player' &&
      _idPattern.hasMatch(parts[2])) {
    return PlayBookLink(parts[2]);
  }
  return null;
}

/// The link of [tap]: the button's id when it is a link, otherwise the
/// payload. Null when neither is one.
NotificationLink? linkOfTap(LocalNotificationTap tap) =>
    parseNotificationLink(tap.actionId) ?? parseNotificationLink(tap.payload);

/// Routes each notification tap on [router] and the one that started the app.
/// Returns the subscription; cancel it when the router is disposed. Never
/// throws.
StreamSubscription<LocalNotificationTap> routeNotificationTaps(
  WidgetRef ref,
  GoRouter router,
) {
  final notifier = ref.read(localNotifierProvider);
  unawaited(() async {
    try {
      final launch = await notifier.launchTap();
      if (launch != null && !handledOutsideRouting(launch)) {
        await _route(ref, router, linkOfTap(launch));
      } else if (launch?.payload == sleepTimerNotificationPayload) {
        showPlayerRoute(router);
      }
    } on Object catch (error) {
      // No plugin in host tests; nothing to route.
      debugPrint('Notification launch tap not read: ${error.runtimeType}');
    }
  }());
  return notifier.taps.listen((tap) {
    if (handledOutsideRouting(tap)) {
      // The sleep timer's own buttons run in the background and never
      // navigate; a tap on its body opens the player.
      if (tap.payload == sleepTimerNotificationPayload &&
          !tap.inBackground &&
          !isSleepTimerActionId(tap.actionId)) {
        showPlayerRoute(router);
      }
      return;
    }
    unawaited(_route(ref, router, linkOfTap(tap)));
  });
}

/// Whether [tap] belongs to the sleep timer: a button that is handled in the
/// background (never a link, never a route) or the notification's body.
bool handledOutsideRouting(LocalNotificationTap tap) =>
    tap.inBackground ||
    isSleepTimerActionId(tap.actionId) ||
    tap.payload == sleepTimerNotificationPayload;

/// Opens what a link asks for on [router]. A null link, an unknown plugin or
/// book, or any failure lands on the Downloads tab. Never throws.
Future<void> _route(
  WidgetRef ref,
  GoRouter router,
  NotificationLink? link,
) async {
  try {
    final done = switch (link) {
      null || OpenDownloadsLink() => false,
      SignInLink(:final pluginId) => await _signIn(ref, router, pluginId),
      PluginSettingsLink(:final pluginId) => await _pluginSettings(
        ref,
        router,
        pluginId,
      ),
      ManageStorageLink() => _manageStorage(router),
      PlayBookLink(:final bookId) => await _play(ref, router, bookId),
    };
    if (!done) router.go(AppRoutes.downloads);
  } on Object catch (error) {
    debugPrint('Notification link failed: ${error.runtimeType}');
    router.go(AppRoutes.downloads);
  }
}

Future<bool> _signIn(WidgetRef ref, GoRouter router, String pluginId) async {
  // Both providers dispose when unwatched: hold them while they are read.
  final holds = <ProviderSubscription<Object?>>[
    ref.listenManual(installedPluginsProvider, (_, _) {}),
  ];
  try {
    final installed = await ref.read(installedPluginsProvider.future);
    final plugin = installed.where((p) => p.pluginId == pluginId).firstOrNull;
    if (plugin == null) return false;
    holds.add(ref.listenManual(pluginAccountProvider(pluginId), (_, _) {}));
    return await _openSignIn(ref, router, plugin.pluginId);
  } finally {
    for (final hold in holds) {
      hold.close();
    }
  }
}

/// The plugin's detail screen, where its settings are, when it is installed.
Future<bool> _pluginSettings(
  WidgetRef ref,
  GoRouter router,
  String pluginId,
) async {
  final hold = ref.listenManual(installedPluginsProvider, (_, _) {});
  try {
    final installed = await ref.read(installedPluginsProvider.future);
    if (installed.every((p) => p.pluginId != pluginId)) return false;
    router.go(pluginDetailLocation(pluginId));
    return true;
  } finally {
    hold.close();
  }
}

bool _manageStorage(GoRouter router) {
  router.go(AppRoutes.libraryStorage);
  return true;
}

Future<bool> _openSignIn(
  WidgetRef ref,
  GoRouter router,
  String pluginId,
) async {
  // The plugin's own screen is where the Sign in button is; back leaves it
  // for the plugin list.
  router.go(pluginDetailLocation(pluginId));
  final account = await ref.read(pluginAccountProvider(pluginId).future);
  // Exactly when the button is offered. Never a spend or an acquisition:
  // this is the same account sign-in the button runs.
  final canSignIn =
      account.signIn == AccountSignIn.signedOut ||
      account.signIn == AccountSignIn.authRequired ||
      account.signIn == AccountSignIn.unknown;
  if (canSignIn) {
    await ref.read(pluginAccountLauncherProvider)?.signIn(pluginId);
  }
  return true;
}

Future<bool> _play(WidgetRef ref, GoRouter router, String bookId) async {
  final result = await ref.read(bookLauncherProvider).resume(bookId);
  if (result != BookLaunchResult.opened) return false;
  showPlayerRoute(router);
  return true;
}
