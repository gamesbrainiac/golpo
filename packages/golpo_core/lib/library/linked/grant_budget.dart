/// The persisted-grant budget (add-library design L2, owner answer Q1).
///
/// Android keeps at most 128 persisted grants per app on Android 8 to 10 and
/// 512 from Android 11, and silently drops the OLDEST ones beyond that, which
/// would make old books go missing. Golpo therefore never takes a grant past
/// `limit - 16` (headroom for folders and a watched folder); files beyond it
/// are not added and not copied, and the summary tells the listener to add
/// their folder with "Folder" instead (one tree grant covers a whole folder).
library;

/// Grants kept free for folders and the watched folder.
const grantHeadroom = 16;

/// The most grants Golpo keeps for a platform limit of [limit].
/// [headroom] is only changed by tests with a tiny fake limit.
int grantBudgetOf(int limit, {int headroom = grantHeadroom}) =>
    limit > headroom ? limit - headroom : 0;

/// A [DocumentAccess] that knows the platform's grant limit. The Android API
/// level decides it (128 on Android 8 to 10, 512 from Android 11), so the
/// platform side reports it; the fake takes it as a constructor argument.
abstract interface class GrantLimitSource {
  /// The most persisted grants the system keeps for the app.
  Future<int> platformGrantLimit();
}

/// Which of the picked single-file grants [candidates] (in pick order) must
/// be refused so the total stays within the budget of [limit].
///
/// The picker already took a grant for every picked document, so [held]
/// (every grant the system holds now) contains them. Grants of books
/// ([referenced]) are never refused and never counted as new. A tree grant
/// counts as one among [held]. Earlier books keep their grants; the picks
/// that do not fit are the LAST ones.
Set<String> grantsOverBudget({
  required Iterable<String> candidates,
  required Set<String> held,
  required Set<String> referenced,
  required int limit,
  int headroom = grantHeadroom,
}) {
  final fresh = <String>{
    for (final c in candidates)
      if (!referenced.contains(c)) c,
  };
  final existing = held.where((g) => !fresh.contains(g)).length;
  final slots = grantBudgetOf(limit, headroom: headroom) - existing;
  if (slots >= fresh.length) return const {};
  return fresh.skip(slots < 0 ? 0 : slots).toSet();
}
