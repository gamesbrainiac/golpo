/// A minimal [HostDispatcher] that routes a host request by its member name
/// (`storage.get`, `secureStorage.set`, ...) to the handler registered for
/// it, so each host service (storage, secure storage, settings, ...) plugs
/// in with its own map of handlers.
library;

import '../runtime/host_bridge.dart';

/// Handles one host member. The plugin id is [HostRequest.pluginId]; the
/// handler validates [HostRequest.args] itself and fails with a
/// [HostCallError].
typedef HostMemberHandler = Future<Object?> Function(HostRequest request);

/// Routes host requests by member name.
final class HostServiceRouter implements HostDispatcher {
  /// A router with no routes; add them with [addAll].
  HostServiceRouter();

  final Map<String, HostMemberHandler> _routes = {};

  /// Registers [handlers] (member name to handler). A member may be
  /// registered once: a duplicate is a programming error and throws
  /// [StateError] before anything of [handlers] is added.
  void addAll(Map<String, HostMemberHandler> handlers) {
    for (final member in handlers.keys) {
      if (_routes.containsKey(member)) {
        throw StateError('Host member $member is already routed');
      }
    }
    _routes.addAll(handlers);
  }

  @override
  Future<Object?> dispatch(HostRequest request) {
    final handler = _routes[request.member];
    if (handler == null) {
      return Future.error(
        const HostCallError(
          'plugin-fault',
          'the host member is not available',
          reason: 'unknown-member',
        ),
      );
    }
    return Future.sync(() => handler(request));
  }
}
