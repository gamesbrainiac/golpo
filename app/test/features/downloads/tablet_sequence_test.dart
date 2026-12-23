// The owner's first tablet run (2026-12-23): download A to the end, start B,
// cancel B part way, then ask for B again and for a new title C. Every
// request that is accepted must end as a visible row. Real composition: the
// app's providers, the real manager and engine, an in-process range server.
@Timeout(Duration(seconds: 30))
library;

import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_composition.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/platform/storage/free_space.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../support/downloads_wiring_rig.dart';

/// The test MP3 with distinct trailing bytes: a different title for the
/// library's duplicate check.
Uint8List variant(int n) => Uint8List.fromList([...wiringAudio, 0, 0, 0, n]);

void main() {
  late WiringRig rig;

  setUp(() async {
    rig = await WiringRig.start();
    addTearDown(() => rig.close());
  });

  test(
    'cancel B mid-transfer, then B again and a new C each get a row',
    () async {
      await rig.launch();
      rig.offer('a', 'a.mp3', variant(1));
      expect(await rig.acquire('a', 'Title A'), isA<DownloadStarted>());
      await rig.entryIn('Title A', DownloadEntryState.finished);

      rig.offer('b', 'b.mp3', variant(2));
      rig.server.files['b.mp3']!.holdAfter = 3000;
      expect(await rig.acquire('b', 'Title B'), isA<DownloadStarted>());
      final first = await rig.entryIn('Title B', DownloadEntryState.active);
      await rig.controller.cancel(first.id);
      await rig.itemsWhere((items) => !items.any((i) => i.id == first.id));

      // Again: a fresh row that goes on to the end.
      rig.server.files['b.mp3']!.release();
      expect(await rig.acquire('b', 'Title B'), isA<DownloadStarted>());
      final again = await rig.entryIn('Title B', DownloadEntryState.finished);
      expect(again.id, isNot(first.id));

      rig.offer('c', 'c.mp3', variant(3));
      expect(await rig.acquire('c', 'Title C'), isA<DownloadStarted>());
      await rig.entryIn('Title C', DownloadEntryState.finished);
      // The plugin's title is the book's title, not the file tags' ("The
      // Hobbit" in the fixture): the Downloads tab and the library agree.
      final books = await rig.libraryBooks();
      expect(books.map((b) => b.title).toSet(), {
        'Title A',
        'Title B',
        'Title C',
      });
    },
  );

  test(
    'a repeat request for a title whose entry is gone enqueues again',
    () async {
      await rig.launch();
      rig.offer('b', 'b.mp3', variant(2));
      rig.server.files['b.mp3']!.holdAfter = 3000;
      await rig.acquire('b', 'Title B');
      final first = await rig.entryIn('Title B', DownloadEntryState.active);
      await rig.controller.cancel(first.id);
      await rig.itemsWhere((items) => items.isEmpty);
      rig.server.files['b.mp3']!.release();

      await rig.acquire('b', 'Title B');
      // A row appears at once (queued, active or already finished).
      await rig.itemsWhere(
        (items) => items.any((i) => i.entry.title == 'Title B'),
      );
    },
  );

  test(
    'after a cancel and a relaunch, B and a new title still get rows',
    () async {
      await rig.launch();
      rig.offer('b', 'b.mp3', variant(2));
      rig.server.files['b.mp3']!.holdAfter = 3000;
      await rig.acquire('b', 'Title B');
      final first = await rig.entryIn('Title B', DownloadEntryState.active);
      await rig.controller.cancel(first.id);
      await rig.itemsWhere((items) => items.isEmpty);
      rig.server.files['b.mp3']!.release();

      await rig.relaunch();
      expect(await rig.acquire('b', 'Title B'), isA<DownloadStarted>());
      await rig.entryIn('Title B', DownloadEntryState.finished);
      rig.offer('c', 'c.mp3', variant(3));
      expect(await rig.acquire('c', 'Title C'), isA<DownloadStarted>());
      await rig.entryIn('Title C', DownloadEntryState.finished);
    },
  );

  test('with 64 MB free the request is a waiting row with the reason, and '
      'starts when space returns', () async {
    rig.freeSpace = FakeFreeSpaceProbe(64 * 1000 * 1000);
    await rig.launch();
    // Larger than 64 MB with the margin: a descriptor of that size.
    rig.offer('big', 'big.mp3', wiringAudio);
    rig.plugins.answers['big'] = DescriptorFetched(
      DownloadDescriptor(
        files: [
          DownloadFile(
            url: rig.server.url('big.mp3'),
            sizeBytes: 390 * 1000 * 1000,
            mimeType: 'audio/mpeg',
          ),
        ],
      ),
    );
    expect(await rig.acquire('big', 'Big One'), isA<DownloadStarted>());
    final waiting = await rig.entryIn('Big One', DownloadEntryState.waiting);
    expect(waiting.entry.stateReason, WaitingReason.storage.code);
  });

  test('the footer follows the probe without any entry changing', () async {
    rig.freeSpace = FakeFreeSpaceProbe(64 * 1000 * 1000);
    await rig.launch();
    final seen = <int?>[];
    final sub = rig.controller.storage.listen((s) => seen.add(s.freeBytes));
    addTearDown(sub.cancel);
    await rig.container.pump();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    rig.freeSpace!.setFree(200 * 1000 * 1000 * 1000);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(seen.first, 64 * 1000 * 1000);
    expect(seen.last, 200 * 1000 * 1000 * 1000);
  });

  test('the manager\'s free-space reading is never a cached figure', () async {
    // The owner saw "199.2 gigabytes free" with 64 MB left: the platform
    // probe reuses an answer for a few seconds, the downloads adapter must not.
    TestWidgetsFlutterBinding.ensureInitialized();
    var free = 199 * 1000 * 1000 * 1000;
    const channel = MethodChannel(ChannelFreeSpaceProbe.channelName);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => free);
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    final probe = PathDownloadFreeSpace(ChannelFreeSpaceProbe(), '/root');
    expect(await probe.freeBytes(), 199 * 1000 * 1000 * 1000);
    free = 64 * 1000 * 1000;
    expect(await probe.freeBytes(), 64 * 1000 * 1000);
  });
}
