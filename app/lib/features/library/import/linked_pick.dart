import 'package:golpo_core/golpo_core.dart';

/// The result of [secureGrants].
class SecuredPick {
  const SecuredPick({required this.kept, required this.lost});

  /// Sources whose read grant is persisted.
  final List<LinkedSource> kept;

  /// Display names of the files whose grant could not be kept.
  final List<String> lost;
}

/// Checks that the system really holds a persisted grant for every picked
/// document (design L1): the picker plugin only logs a failed
/// `takePersistableUriPermission`. A document without a grant is asked for
/// again with [DocumentAccess.takeGrant] and checked once more; one whose
/// grant still is not there (or whose request threw) is left out.
Future<SecuredPick> secureGrants(
  List<LinkedSource> sources,
  DocumentAccess access,
) async {
  Future<Set<String>> held() async => {
    for (final g in await access.persistedGrants()) g.uri,
  };

  var grants = await held();
  final missing = [
    for (final s in sources)
      if (!grants.contains(s.grantUri)) s,
  ];
  if (missing.isNotEmpty) {
    for (final s in missing) {
      try {
        await access.takeGrant(s.grantUri);
      } on DocumentException {
        // Checked below: the grant is not there.
      }
    }
    grants = await held();
  }
  final kept = <LinkedSource>[];
  final lost = <String>[];
  for (final s in sources) {
    if (grants.contains(s.grantUri)) {
      kept.add(s);
    } else {
      lost.add(s.displayName);
    }
  }
  return SecuredPick(kept: kept, lost: lost);
}
