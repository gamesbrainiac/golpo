/// What a download manager still holds of a secret-bearing URL (DBR-206,
/// add-librivox-debrid design D9), read through its public surface.
///
/// The manager's only URL-capable field is `_descriptors` (read by
/// `descriptorOf`); `secret_url_lifetime_test.dart` pins that by reading the
/// manager's source, so a new field fails until reviewed. The descriptor
/// refresher's per-entry state is read through `refreshCount` and
/// `isRefreshing`, the engine through `running`.
library;

import 'download_manager_rig.dart';

extension SecretUrlProbe on DownloadManagerRig {
  /// Every URL the manager holds for an entry it has ever been given
  /// (from [entryIds], plus [extraIds]), as text; plus a marker for each
  /// entry the refresher or the engine still tracks.
  List<String> heldUrls({Iterable<String> extraIds = const []}) {
    final out = <String>[];
    for (final id in {...entryIds.values, ...extraIds}) {
      final d = manager.descriptorOf(id);
      if (d != null) {
        out.addAll([for (final f in d.files) '${f.url}']);
      }
      if (refresher.refreshCount(id) > 0 || refresher.isRefreshing(id)) {
        out.add('refresher state of $id');
      }
    }
    for (final t in engine.running) {
      out.add('engine transfer $t');
    }
    return out;
  }
}
