@Tags(['bookmarks'])
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../steps/playback_world.dart';
import '../steps/registry.dart';

const _min = Duration(minutes: 1);

Future<List<Bookmark>> _all(PlaybackWorld w) =>
    w.bookmarks.list(PlaybackWorld.bookId);

void main() {
  late PlaybackWorld w;
  setUp(() async {
    w = PlaybackWorld.of(ScenarioContext());
    await w.ensureLoaded();
  });

  test('settings default to on', () async {
    expect(await w.settings.autoBookmarkOnPlay(), isTrue);
    expect(await w.settings.autoBookmarkOnSkip(), isTrue);
  });

  test('skip buttons and short seeks add nothing, long ones do', () async {
    await w.settings.setAutoBookmarkOnPlay(on: false);
    await w.seek(const Duration(minutes: 10));
    // 10:00 from 0:00 is long: bookmark at 0:00.
    expect((await _all(w)).map((b) => b.positionMs), [0]);
    await w.engine.skipForward();
    await w.engine.skipBack();
    await w.seek(const Duration(minutes: 10, seconds: 30));
    await w.seek(const Duration(minutes: 10, seconds: 20));
    expect(await _all(w), hasLength(1));
    await w.seek(const Duration(minutes: 10, seconds: 20) - _min);
    // Backwards by a minute is more than the 15 s skip back.
    expect((await _all(w)).map((b) => b.positionMs), [0, 620000]);
  });

  test('a manual bookmark at the second blocks the automatic one', () async {
    await w.bookmarks.add(PlaybackWorld.bookId, 0);
    await w.play();
    expect(await w.bookmarks.count(PlaybackWorld.bookId), 1);
  });

  test('play bookmarks the position before the smart rewind', () async {
    await w.seek(const Duration(minutes: 30));
    await w.settings.setAutoBookmarkOnSkip(on: false);
    await w.pause();
    await w.advance(const Duration(minutes: 5));
    await w.play();
    final auto = (await _all(w))
        .where((b) => !b.isManual)
        .map((b) => b.positionMs);
    expect(auto, contains(const Duration(minutes: 30).inMilliseconds));
  });
  test('on play off: starting playback adds none, at once', () async {
    await w.settings.setAutoBookmarkOnPlay(on: false);
    await w.play();
    expect(await _all(w), isEmpty);
    await w.pause();
    await w.settings.setAutoBookmarkOnPlay(on: true);
    await w.play();
    expect(await _all(w), hasLength(1));
  });

  test('on skip off: a long seek adds none, a short one never does', () async {
    await w.settings.setAutoBookmarkOnPlay(on: false);
    await w.settings.setAutoBookmarkOnSkip(on: false);
    await w.seek(const Duration(minutes: 10));
    await w.seek(const Duration(minutes: 10, seconds: 5));
    expect(await _all(w), isEmpty);
    await w.settings.setAutoBookmarkOnSkip(on: true);
    await w.seek(const Duration(minutes: 10, seconds: 10));
    expect(await _all(w), isEmpty, reason: 'a short move adds none');
    // Turning on never back-fills; the next long seek does.
    await w.seek(const Duration(minutes: 40));
    expect(await _all(w), hasLength(1));
  });

  test('both off: manual bookmarks still work', () async {
    await w.settings.setAutoBookmarkOnPlay(on: false);
    await w.settings.setAutoBookmarkOnSkip(on: false);
    await w.play();
    await w.seek(const Duration(minutes: 30));
    await w.bookmarks.add(PlaybackWorld.bookId, 1000);
    final all = await _all(w);
    expect(all, hasLength(1));
    expect(all.single.isManual, isTrue);
  });
}
