/// A scripted [NotificationPermissionPort].
library;

import 'dart:async';

import '../notification_permission.dart';

/// A notification permission for tests. [request] counts the prompts and
/// answers with [answer], or stays open until [respond] when [holdPrompt].
final class FakeNotificationPermissionPort
    implements NotificationPermissionPort {
  /// Creates a port whose status is [current].
  FakeNotificationPermissionPort([
    this.current = NotificationPermissionStatus.denied,
  ]);

  /// The status now.
  NotificationPermissionStatus current;

  /// What a prompt answers with when it is not held.
  NotificationPermissionStatus answer = NotificationPermissionStatus.denied;

  /// When true, a prompt stays open until [respond].
  bool holdPrompt = false;

  /// When true, [request] throws.
  bool failing = false;

  /// How many prompts were shown.
  int requests = 0;

  Completer<NotificationPermissionStatus>? _open;

  /// Whether a prompt is open.
  bool get promptOpen => _open != null;

  @override
  Future<NotificationPermissionStatus> status() async => current;

  @override
  Future<NotificationPermissionStatus> request() {
    requests++;
    if (failing) return Future.error(StateError('no activity'));
    if (!holdPrompt) return Future.value(current = answer);
    return (_open = Completer<NotificationPermissionStatus>()).future;
  }

  /// The user answers the open prompt.
  void respond(NotificationPermissionStatus result) {
    current = result;
    _open?.complete(result);
    _open = null;
  }
}
