/// Steps of `features/downloads/play-while-downloading.feature` (SRD-315):
/// a real manager, store, hand-off handler, `DownloadBookSource`,
/// `DownloadPlaybackHandover` and `PlaybackEngine` on the fakes
/// (`DownloadPlaybackRig`). Every file lasts 10 minutes.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/download_playback_rig.dart';
import 'registry.dart';

const _key = 'downloads.playback-rig';
const _rememberedKey = 'downloads.playback-position';
const _title = 'Book';

DownloadPlaybackRig _rig(ScenarioContext ctx) =>
    ctx[_key] as DownloadPlaybackRig? ??
    (throw StateError('No download book source in this scenario'));

/// Registers the play-while-downloading steps of the downloads feature.
void registerDownloadsPlaybackSteps(StepRegistry registry) {
  registry
    ..define('a download book source with file {int} of {int} complete', (
      ctx,
      args,
    ) async {
      final complete = args[0]! as int;
      final files = args[1]! as int;
      final rig = DownloadPlaybackRig();
      ctx[_key] = rig;
      addTearDown(rig.close);
      ctx['$_key.book'] = await rig.enqueue(_title, files: files);
      for (var i = 0; i < complete; i++) {
        await rig.completeFile(_title, i);
      }
      expect(
        await rig.source
            .watchAvailableFiles(ctx['$_key.book']! as String)
            .first,
        {for (var i = 0; i < complete; i++) i},
      );
    })
    ..define('the player is playing file {int}', (ctx, args) async {
      final rig = _rig(ctx);
      final index = (args[0]! as int) - 1;
      await rig.engine.load(ctx['$_key.book']! as String);
      final t = rig.state.timeline!;
      await rig.engine.seek(t.fileStart(index));
      await rig.engine.play();
      await rig.advance(const Duration(seconds: 5));
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.fileIndex, index);
      expect(rig.state.downloading, isTrue);
    })
    ..define('playback reaches the end of the last complete file', (
      ctx,
      args,
    ) async {
      final rig = _rig(ctx);
      final playable = rig.state.availability!.playableFiles;
      final end = rig.state.timeline!.fileStart(playable);
      await rig.advance(end - rig.state.position + const Duration(seconds: 2));
    })
    ..define('the player waits', (ctx, args) async {
      final rig = _rig(ctx);
      expect(rig.state.status, PlaybackStatus.waiting);
      expect(rig.state.position, rigFileLength);
      expect(rig.backend.status.isSounding, isFalse);
    })
    ..define('the player resumes automatically when the next file completes', (
      ctx,
      args,
    ) async {
      final rig = _rig(ctx);
      await rig.completeFile(_title, 1);
      await rig.advance(const Duration(seconds: 1));
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.fileIndex, 1);
      expect(rig.state.position, rigFileLength + const Duration(seconds: 1));
    })
    ..define('the user cancels the download while listening', (
      ctx,
      args,
    ) async {
      final rig = _rig(ctx);
      final outcome = await rig.downloads.manager.cancel(
        rig.downloads.idOf(_title),
      );
      expect(outcome, isA<ControlDone>());
      await rig.settle();
    })
    ..define('playback of completed files continues until they end', (
      ctx,
      args,
    ) async {
      final rig = _rig(ctx);
      await rig.advance(const Duration(minutes: 1));
      expect(rig.state.status, PlaybackStatus.playing);
      final end = rig.state.timeline!.fileStart(1);
      await rig.advance(end - rig.state.position - const Duration(seconds: 1));
      expect(rig.state.status, PlaybackStatus.playing);
      await rig.advance(const Duration(seconds: 3));
    })
    ..define('playback then stops with {string}', (ctx, args) {
      final rig = _rig(ctx);
      expect(rig.state.status, PlaybackStatus.error);
      expect(rig.state.isPlaying, isFalse);
      final stop = rig.state.error!.downloadStop;
      expect(stop, isNotNull);
      expect(DownloadPlaybackStrings.forStop(stop!), args[0]! as String);
    })
    ..define('the download completes during playback', (ctx, args) async {
      final rig = _rig(ctx);
      final files = rig.state.timeline!.fileCount;
      ctx[_rememberedKey] = rig.state.position;
      for (var i = 1; i < files; i++) {
        await rig.completeFile(_title, i);
      }
      expect(
        (await rig.downloads.entryOf(_title)).state,
        DownloadEntryState.finished,
      );
    })
    ..define('playback continues at the same position from the library copy', (
      ctx,
      args,
    ) async {
      final rig = _rig(ctx);
      final id = ctx['$_key.book']! as String;
      expect(rig.results.single.switched, isTrue);
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.position, ctx[_rememberedKey]);
      expect(rig.backend.sources.map((s) => s.location), [
        for (var i = 0; i < rig.state.timeline!.fileCount; i++)
          DownloadPlaybackRig.libraryFile(id, i),
      ]);
      expect(rig.mem.filesUnder('/downloads'), isEmpty);
      await rig.advance(const Duration(seconds: 1));
      expect(
        rig.state.position,
        (ctx[_rememberedKey]! as Duration) + const Duration(seconds: 1),
      );
    });
}
