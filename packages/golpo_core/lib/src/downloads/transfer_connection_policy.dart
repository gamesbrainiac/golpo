/// The one place the Dart range engine asks before it connects anywhere
/// (add-search-and-downloads design "Security", task 3.7).
///
/// The engine never follows a redirect by itself: the first request and
/// every redirect hop are put to [TransferConnectionPolicy.check] first, and
/// a refusal fails the transfer with [TransferFailureKind.unsafeLink].
/// There is deliberately no default implementation: the production policy
/// is `SecureTransferPolicy` (task 3.7; HTTPS only, allowlist,
/// private-address refusal, pinned addresses), and tests supply a permissive
/// one for the plain-HTTP loopback fake server.
library;

import 'transfer_engine.dart';

/// What a [TransferConnectionPolicy] decided about one connection.
sealed class ConnectionDecision {
  const ConnectionDecision();
}

/// The engine may connect. The production policy answers with its
/// subclass `PinnedConnectionAllowed` (`package:golpo_core/downloads_io.dart`),
/// which carries the vetted addresses the engine must connect to.
base class ConnectionAllowed extends ConnectionDecision {
  const ConnectionAllowed();
}

/// The engine must not connect; the transfer fails with
/// [TransferFailureKind.unsafeLink].
final class ConnectionRefused extends ConnectionDecision {
  const ConnectionRefused(this.reason);

  /// Diagnostic text for [TransferFailed.detail]; never a URL, header or key.
  final String reason;
}

/// Decides every connection of a transfer.
abstract interface class TransferConnectionPolicy {
  /// Whether the engine may request [target] while fetching [request].
  /// [hop] is 0 for `request.url` and n for the target of the n-th redirect
  /// of the same attempt (each retry starts again at hop 0). Called before
  /// any byte is sent to [target].
  Future<ConnectionDecision> check(
    TransferRequest request,
    Uri target, {
    required int hop,
  });
}
