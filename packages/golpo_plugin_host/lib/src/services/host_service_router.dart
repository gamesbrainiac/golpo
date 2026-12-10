/// Routes host calls to services by member name (`fetch`, `storage.get`,
/// ...). Each service registers the members it implements; a member nobody
/// registered fails with `plugin-fault` reason `host-unavailable`.
library;

import '../runtime/host_bridge.dart';

/// One host member's implementation.
typedef HostMemberHandler = Future<Object?> Function(HostRequest request);

/// A [HostDispatcher] that looks the member up in a table.
final class HostServiceRouter implements HostDispatcher {
  HostServiceRouter([Map<String, HostMemberHandler> members = const {}])
    : _members = {...members};

  final Map<String, HostMemberHandler> _members;

  /// Registers [handler] for [member]. A member can have one handler.
  void register(String member, HostMemberHandler handler) {
    if (_members.containsKey(member)) {
      throw StateError('host member $member already has a handler');
    }
    _members[member] = handler;
  }

  @override
  Future<Object?> dispatch(HostRequest request) {
    final handler = _members[request.member];
    if (handler == null) {
      return Future.error(
        const HostCallError(
          'plugin-fault',
          'This host member is not available',
          reason: 'host-unavailable',
        ),
      );
    }
    return handler(request);
  }
}
