/// Name resolution and pinned TCP connects for the secure HTTP clients
/// (moved unchanged from golpo_plugin_host's secure HTTP client, task 3.3 of
/// add-plugin-runtime, so the download engine can reuse them; task 3.7 of
/// add-search-and-downloads).
library;

import 'dart:io';

/// Resolves host names to addresses. Injected so tests never touch real
/// DNS.
abstract interface class HostResolver {
  /// Every address [host] (a normalised name, never an IP literal)
  /// resolves to.
  Future<List<InternetAddress>> lookup(String host);
}

/// [HostResolver] backed by the system resolver.
final class SystemHostResolver implements HostResolver {
  const SystemHostResolver();

  @override
  Future<List<InternetAddress>> lookup(String host) =>
      InternetAddress.lookup(host);
}

/// Opens a TCP connection to one exact address. Injected so tests can route
/// connections to loopback servers while recording the vetted address.
abstract interface class PinnedConnector {
  /// Starts a TCP connection to [address] (already vetted) on [port],
  /// without resolving anything. A [RawSocket], so the client keeps a
  /// handle it can close during the TLS handshake (see
  /// `pinned_tls_socket.dart`).
  PendingConnection startConnect(InternetAddress address, int port);
}

/// A TCP connection being made.
final class PendingConnection {
  PendingConnection(this.socket, this.cancel);

  /// Completes with the connected socket.
  final Future<RawSocket> socket;

  /// Stops the attempt if it has not connected yet.
  final void Function() cancel;
}

/// [PinnedConnector] backed by [RawSocket.startConnect].
final class SystemPinnedConnector implements PinnedConnector {
  const SystemPinnedConnector();

  @override
  PendingConnection startConnect(InternetAddress address, int port) {
    ConnectionTask<RawSocket>? task;
    var cancelled = false;
    final socket = RawSocket.startConnect(address, port).then((t) {
      task = t;
      if (cancelled) t.cancel();
      return t.socket;
    });
    return PendingConnection(socket, () {
      cancelled = true;
      task?.cancel();
    });
  }
}
