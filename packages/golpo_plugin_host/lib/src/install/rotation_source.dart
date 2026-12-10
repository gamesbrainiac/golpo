/// How key rotation statements reach the installer (task 5.6; design D9:
/// an update "must be signed by the pinned key or by a new key with a
/// rotation statement signed by the pinned key").
///
/// Decided: the design does not say where a package carries its rotation
/// statements, and the archive format is closed (the archive reader refuses
/// unknown entries, which keeps the archive pipeline and its fuzzing
/// unchanged). Statements are therefore a separate input supplied by the
/// source next to the package: a source that has them (a release asset or a
/// file beside a manifest link, a bundled directory) wraps itself in
/// [WithRotationStatements]. The installer passes them to
/// `TrustStore.evaluatePackage`; they are only looked at when the package is
/// signed by a key other than the pinned one, and a statement only ever
/// counts when it verifies against the pin (`verifyRotationChain`), so where
/// they come from adds no trust.
library;

import 'dart:typed_data';

import '../trust/key_rotation.dart';
import 'install_source.dart';

/// [source] together with the raw rotation statement files that go with
/// its package, in chain order (oldest first). The bytes are copied.
final class WithRotationStatements implements InstallSource {
  WithRotationStatements(this.source, List<List<int>> statements)
    : rotationStatements = List.unmodifiable([
        for (final s in statements.take(maxRotationChainLength + 1))
          Uint8List.fromList(s),
      ]);

  /// The package source.
  final InstallSource source;

  /// The statement files. At most one more than the longest chain is kept,
  /// so an overlong chain is still refused as too long.
  final List<List<int>> rotationStatements;

  @override
  InstallSourceKind get kind => source.kind;

  @override
  String get origin => source.origin;

  @override
  Stream<List<int>> open() => source.open();
}

/// The rotation statements [source] carries (none unless it is a
/// [WithRotationStatements]).
List<List<int>> rotationStatementsOf(InstallSource source) =>
    source is WithRotationStatements ? source.rotationStatements : const [];
