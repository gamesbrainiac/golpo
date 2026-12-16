import '../library_repository.dart';
import 'document_access.dart';

/// Releases the persisted grants no book part refers to any more (add-library
/// design L5). Shared by delete and "Find the file" so there is one path:
/// candidates go through `claimGrantsForRelease` (which records them in
/// `linked_grants`), each release that works is forgotten, and a release that
/// fails leaves its row for `pendingGrantReleases` to retry later.
final class GrantReleaser {
  GrantReleaser(this._repo, this._documents);

  final LibraryRepository _repo;
  final DocumentAccess? _documents;

  /// Releases the grants among [candidates] that no part refers to. Never
  /// throws: a failure leaves the `linked_grants` row for the sweep.
  Future<void> releaseUnused(Iterable<String> candidates) async {
    if (candidates.isEmpty) return;
    try {
      final unused = await _repo.claimGrantsForRelease(candidates);
      await release(unused);
    } on Object {
      // The sweep finds the grants through `linked_grants` next start.
    }
  }

  /// Releases each of [uris] and forgets the ones that worked; returns the
  /// ones that did not.
  Future<List<String>> release(List<String> uris) async {
    final documents = _documents;
    final failed = <String>[];
    final released = <String>[];
    for (final uri in uris) {
      try {
        if (documents == null) throw StateError('No document access');
        await documents.releaseGrant(uri);
        released.add(uri);
      } on Object {
        failed.add(uri);
      }
    }
    if (released.isNotEmpty) await _repo.forgetGrants(released);
    return failed;
  }
}
