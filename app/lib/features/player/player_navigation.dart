import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:golpo/features/player/full_screen_player.dart'
    show playerRoutePath;

/// The routers that have a full-screen player pushed by [showPlayerRoute]
/// still open (the route location changes only after the push is processed).
final _playerPushed = Expando<bool>('player pushed');

/// Opens the full-screen player over the current screen unless it is open
/// already or being opened (a double tap, or a notification tap while the
/// player is showing, opens it once). Returns whether a push was started.
///
/// The one place that pushes the player: the library rows and the media
/// notification both go through it, so they behave alike.
bool showPlayerRoute(GoRouter router) {
  if (_playerPushed[router] == true) return false;
  if (router.routerDelegate.currentConfiguration.uri.path == playerRoutePath) {
    return false;
  }
  _playerPushed[router] = true;
  unawaited(
    router
        .push<void>(playerRoutePath)
        .whenComplete(() => _playerPushed[router] = null),
  );
  return true;
}
