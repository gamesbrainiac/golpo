/// Hand-off handlers keyed by entry kind (design D14). The audiobook handler
/// (library import) and the text handler (add-companion-texts) are later
/// tasks; this is the seam they plug into.
library;

import '../../library/db/tables.dart' show DownloadKind;
import 'download_models.dart';

/// One finished file, in staging.
final class HandoffFile {
  const HandoffFile({
    required this.ordinal,
    required this.path,
    required this.mimeType,
  });

  final int ordinal;

  /// Absolute path of the verified, plain file.
  final String path;
  final String mimeType;
}

/// What a handler receives.
final class HandoffRequest {
  const HandoffRequest({required this.entry, required this.files});

  /// The entry (its `bookId` is the id the book keeps).
  final DownloadEntry entry;

  /// Every file, ordered by ordinal.
  final List<HandoffFile> files;

  /// A repeat after a crash carries the same key, so a handler can make it a
  /// no-op.
  String get idempotencyKey => entry.id;
}

/// Takes finished files into their destination.
abstract interface class HandoffHandler {
  /// Completes only once the destination holds the files. Throws to refuse;
  /// the entry then needs attention and the files stay.
  Future<void> handOff(HandoffRequest request);
}

/// A handler refuses for good: the entry goes to needs-attention with [code]
/// (and [fix], the manager's retry fix when null) and its files stay. Any
/// other error thrown by a handler gets the manager's `handoff-failed` code.
final class HandoffRefused implements Exception {
  const HandoffRefused(this.code, {this.fix});

  /// Stable code of why the destination refused.
  final String code;

  /// Stable code of the fix to offer; null for the default (retry).
  final String? fix;

  @override
  String toString() => 'HandoffRefused($code)';
}

/// No handler is registered for [kind].
final class UnknownHandoffKind implements Exception {
  const UnknownHandoffKind(this.kind);

  final DownloadKind kind;

  @override
  String toString() => 'UnknownHandoffKind(${kind.name})';
}

/// [register] was called twice for [kind].
final class HandoffKindAlreadyRegistered implements Exception {
  const HandoffKindAlreadyRegistered(this.kind);

  final DownloadKind kind;

  @override
  String toString() => 'HandoffKindAlreadyRegistered(${kind.name})';
}

/// The handlers by kind.
final class HandoffRegistry {
  final Map<DownloadKind, HandoffHandler> _handlers = {};

  /// Registers [handler] for [kind]; a second registration for the same kind
  /// throws [HandoffKindAlreadyRegistered] (two owners would be a bug).
  void register(DownloadKind kind, HandoffHandler handler) {
    if (_handlers.containsKey(kind)) throw HandoffKindAlreadyRegistered(kind);
    _handlers[kind] = handler;
  }

  /// Whether [kind] has a handler.
  bool handles(DownloadKind kind) => _handlers.containsKey(kind);

  /// The handler for [kind]; throws [UnknownHandoffKind] when none.
  HandoffHandler lookup(DownloadKind kind) =>
      _handlers[kind] ?? (throw UnknownHandoffKind(kind));

  /// Hands [request] to the handler of its entry's kind.
  Future<void> handOff(HandoffRequest request) async =>
      lookup(request.entry.kind).handOff(request);
}
