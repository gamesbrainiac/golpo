@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';

void main() {
  late DownloadManagerRig rig;

  setUp(() => rig = DownloadManagerRig());
  tearDown(() => rig.close());

  group('cancel every download of one plugin (PLG-621)', () {
    test('zero in progress: counts zero and cancels nothing', () async {
      expect(await rig.manager.inProgressCountFor(rigPluginId), 0);
      final r = await rig.manager.cancelAllFor(rigPluginId);
      expect((r.cancelled, r.kept), (0, 0));
    });

    test('counts and cancels queued, active, paused and text entries, '
        'leaving other plugins and finished ones', () async {
      await rig.enqueue('A');
      await rig.enqueue('B');
      await rig.enqueue('C');
      await rig.enqueue('T', kind: DownloadKind.text);
      await rig.enqueue('Other', pluginId: 'other-plugin');
      await rig.manager.pause(rig.idOf('B'));
      await rig.finishTitle('C');
      await rig.settle();
      final before = await rig.manager.inProgressCountFor(rigPluginId);
      expect(before, 3);
      expect(await rig.manager.inProgressCountFor('other-plugin'), 1);

      final r = await rig.manager.cancelAllFor(rigPluginId);
      await rig.settle();
      expect((r.cancelled, r.kept), (3, 0));
      expect(await rig.manager.inProgressCountFor(rigPluginId), 0);
      expect(await rig.manager.inProgressCountFor('other-plugin'), 1);
      expect(rig.cancelPrompts, isEmpty);
      expect(await rig.store.find(rig.idOf('A')), isNull);
      expect(await rig.store.find(rig.idOf('T')), isNull);
      expect(
        (await rig.store.find(rig.idOf('C')))!.entry.state,
        DownloadEntryState.finished,
      );
      expect(await rig.store.find(rig.idOf('Other')), isNotNull);
    });
  });
}
