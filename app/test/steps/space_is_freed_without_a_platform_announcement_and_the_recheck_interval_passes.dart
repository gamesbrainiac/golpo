import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_policy.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/storage_recheck_world.dart';

/// Usage: space is freed without a platform announcement and the recheck interval passes
Future<void>
spaceIsFreedWithoutAPlatformAnnouncementAndTheRecheckIntervalPasses(
  WidgetTester tester,
) async {
  final rig = storageRig!;
  // The timer was asked for the interval the policy names.
  expect(DownloadsPolicy.storageRecheckInterval, const Duration(seconds: 15));
  expect(rig.clock.repeating, hasLength(1));
  rig.freeSpace!.free = 50 * 1000 * 1000 * 1000; // silent: no announcement
  await tester.runAsync(() async {
    rig.clock.tickRepeating();
    // The test binding answers every HTTP request with 400, so the entry
    // cannot finish here (wiring_test.dart runs it to the end): it is enough
    // that it left "waiting" by itself.
    await rig.itemsWhere(
      (items) => items.any(
        (i) =>
            i.entry.title == 'Too Big' &&
            i.entry.state != DownloadEntryState.waiting,
      ),
    );
  });
}
