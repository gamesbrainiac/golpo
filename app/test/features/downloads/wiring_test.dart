// The download pipeline wired into the app (task 3.37 of
// add-search-and-downloads): from the acquisition flow's download step to a
// book in the library, through the app's own providers, the real core
// objects, a real library database file, real folders and an in-process
// range server. No network, no wall-clock waits: the core's clock fires its
// timers at once.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_fix_actions.dart';
import 'package:golpo/features/downloads/downloads_text.dart';
import 'package:golpo/features/downloads/manager_downloads_controller.dart';
import 'package:golpo/features/downloads/network_settings_providers.dart';
import 'package:golpo/platform/storage/free_space.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../support/downloads_wiring_rig.dart';

void main() {
  late WiringRig rig;

  setUp(() async {
    rig = await WiringRig.start();
    addTearDown(() => rig.close());
  });

  Future<LibraryBook> bookFrom(String itemId) async {
    final url = pluginBookSourceUrl(wiringPluginId, itemId);
    final books = await rig.libraryBooks();
    return books.singleWhere((b) => b.sourceUrl == url);
  }

  test('a confirmed acquisition downloads, verifies and lands in the '
      'library', () async {
    await rig.launch();
    rig.offer(
      'dracula',
      'dracula.mp3',
      wiringAudio,
      sha256: await rig.sha256Of(wiringAudio),
    );
    // Hold the transfer half way, so the tab sees it progress.
    rig.server.files['dracula.mp3']!.holdAfter = 3000;

    final started = await rig.acquire('dracula', 'Dracula');
    expect(started, isA<DownloadStarted>());

    final midway = await rig.itemsWhere(
      (items) => items.any(
        (i) =>
            i.entry.state == DownloadEntryState.active &&
            i.bytesDone >= 3000 &&
            i.bytesDone < i.totalBytes,
      ),
    );
    expect(midway.single.entry.title, 'Dracula');
    expect(midway.single.sourceName, 'Mock Store');
    expect(midway.single.percent, inInclusiveRange(1, 99));
    rig.server.files['dracula.mp3']!.release();

    final done = await rig.entryIn('Dracula', DownloadEntryState.finished);
    expect(done.bytesDone, wiringAudio.length);

    final book = await bookFrom('dracula');
    expect(book.id, done.entry.bookId, reason: 'the book id from enqueue');
    expect(book.sourceId, wiringPluginId);
    final storage = await rig.controller.storage.first;
    expect(storage.downloadedBytes, wiringAudio.length);
    expect(storage.inProgressBytes, 0);

    await rig.controller.openInLibrary(book.id);
    expect(rig.opened, [book.id]);

    await rig.controller.clearFinished(done.id);
    await rig.itemsWhere((items) => items.isEmpty);
    expect(await bookFrom('dracula'), isNotNull, reason: 'the book stays');
  });

  test('an AES-CTR title is decrypted before the library gets it', () async {
    await rig.launch();
    final key = ContentKey(
      scheme: ContentKeyScheme.aes128Ctr,
      key: List.generate(16, (i) => 0x10 + i),
      iv: List.generate(16, (i) => 0x40 + i),
    );
    final cipher = await rig.encryptCtr(wiringAudio, key);
    expect(cipher, isNot(wiringAudio));
    rig.offer(
      'carmilla',
      'carmilla.bin',
      cipher,
      sha256: await rig.sha256Of(cipher),
      contentKey: key,
    );

    expect(await rig.acquire('carmilla', 'Carmilla'), isA<DownloadStarted>());
    final done = await rig.entryIn('Carmilla', DownloadEntryState.finished);

    final book = await bookFrom('carmilla');
    expect(book.id, done.entry.bookId);
    // The key is gone once the book is handed off.
    expect(await rig.plugins.contentKeys.read(done.entry.bookId), isNull);
  });

  test('a checksum mismatch needs attention and offers Retry', () async {
    await rig.launch();
    rig.offer('bad', 'bad.mp3', wiringAudio, sha256: 'ab' * 32);

    expect(await rig.acquire('bad', 'Bad Copy'), isA<DownloadStarted>());
    final item = await rig.entryIn(
      'Bad Copy',
      DownloadEntryState.needsAttention,
    );
    expect(attentionFixesFor(item), [AttentionFix.retry, AttentionFix.remove]);
    expect(DownloadsText.attentionFor(item.entry.stateReason), isNotNull);
    expect(await rig.libraryBooks(), isEmpty);
  });

  test(
    'a sign-in the source asks for is offered, and Sign in resumes',
    () async {
      await rig.launch();
      rig.offer('vault', 'vault.mp3', wiringAudio);
      // The link is refused once; the refresh then says sign in.
      rig.server.files['vault.mp3']!
        ..refuseWith = HttpStatus.unauthorized
        ..refusals = 1;
      rig.plugins.refreshAnswers['vault'] = const DescriptorFetchFailed(
        DescriptorFetchError.authRequired,
      );

      expect(await rig.acquire('vault', 'Vault'), isA<DownloadStarted>());
      final item = await rig.entryIn(
        'Vault',
        DownloadEntryState.needsAttention,
      );
      expect(item.entry.attentionFix, DownloadManager.signInFix);
      expect(attentionFixesFor(item).first, AttentionFix.signIn);

      rig.plugins.refreshAnswers.remove('vault');
      expect(await rig.controller.resumeAfterSignIn(wiringPluginId), 1);
      await rig.entryIn('Vault', DownloadEntryState.finished);
      expect(await bookFrom('vault'), isNotNull);
    },
  );

  test('a download killed half way resumes from its part file at the next '
      'launch', () async {
    await rig.launch();
    rig.offer('long', 'long.mp3', wiringAudio);
    rig.server.files['long.mp3']!.holdAfter = 3000;

    expect(await rig.acquire('long', 'Long Book'), isA<DownloadStarted>());
    final midway = await rig.itemsWhere(
      (items) => items.any((i) => i.bytesDone >= 3000),
    );
    final id = midway.single.id;

    await rig.relaunch();
    final part = File('${rig.root}/Downloads/$id/0.part');
    // The new scope resumed with a range request for the rest.
    await rig.entryIn('Long Book', DownloadEntryState.finished);
    final ranged = rig.server.requests.where((r) => r.range != null).toList();
    expect(ranged.last.range, 'bytes=3000-');
    expect(ranged.last.status, HttpStatus.partialContent);
    expect(part.existsSync(), isFalse, reason: 'moved on to the library');
    final book = await bookFrom('long');
    expect(book.id, midway.single.entry.bookId);
  });

  test('a cancel during the hand-off says the download had already '
      'finished, and the book stays', () async {
    final handingOff = Completer<void>();
    final gate = Completer<void>();
    rig.interceptHandoff = (library) => (download) async {
      if (!handingOff.isCompleted) handingOff.complete();
      await gate.future;
      return library(download);
    };
    await rig.launch();
    rig.offer('late', 'late.mp3', wiringAudio);

    expect(await rig.acquire('late', 'Late Cancel'), isA<DownloadStarted>());
    await handingOff.future;
    final controller = rig.controller as ManagerDownloadsController;
    final notice = controller.notices.first;
    final items = await controller.snapshot();
    await controller.cancel(items.single.id);
    expect(await notice, DownloadsText.alreadyFinished);

    gate.complete();
    await rig.entryIn('Late Cancel', DownloadEntryState.finished);
    expect(await bookFrom('late'), isNotNull);
  });

  test('switching Wi-Fi only off moves a title waiting for Wi-Fi', () async {
    rig.connectivity.kind = NetworkKind.cellular;
    await rig.launch();
    rig.offer('mobile', 'mobile.mp3', wiringAudio);

    expect(await rig.acquire('mobile', 'On The Go'), isA<DownloadStarted>());
    final waiting = await rig.entryIn('On The Go', DownloadEntryState.waiting);
    expect(waiting.entry.stateReason, WaitingReason.wifi.code);

    // The same settings object the Settings screen writes through.
    final settings = await rig.container.read(
      downloadNetworkSettingsProvider.future,
    );
    expect(identical(settings, rig.composition.networkSettings), isTrue);
    await settings.setWifiOnly(false);
    await rig.entryIn('On The Go', DownloadEntryState.finished);
  });

  test('an entry larger than the free space waits, then starts when space '
      'appears', () async {
    rig.freeSpace = FakeFreeSpaceProbe(100);
    await rig.launch();
    rig.offer('big', 'big.mp3', wiringAudio);

    expect(await rig.acquire('big', 'Too Big'), isA<DownloadStarted>());
    final waiting = await rig.entryIn('Too Big', DownloadEntryState.waiting);
    expect(waiting.entry.stateReason, WaitingReason.storage.code);
    expect(DownloadsText.waiting(waiting.entry), 'Not enough storage');
    expect(waiting.shortfall, isNotNull);
    expect(waiting.shortfall!.message, startsWith('Needs '));
    expect(waiting.shortfall!.message, endsWith('100 B free'));
    final footer = await rig.controller.storage.first;
    expect(footer.freeBytes, 100);
    expect(DownloadsText.storageSummary(footer), endsWith('100 B free'));

    rig.freeSpace!.setFree(50 * 1000 * 1000 * 1000);
    await rig.entryIn('Too Big', DownloadEntryState.finished);
    final after = await rig.controller.storage.first;
    expect(DownloadsText.storageSummary(after), endsWith('50 GB free'));
  });

  test('unknown free space never blocks and the footer says so', () async {
    rig.freeSpace = FakeFreeSpaceProbe();
    await rig.launch();
    rig.offer('any', 'any.mp3', wiringAudio);

    expect(await rig.acquire('any', 'Any Size'), isA<DownloadStarted>());
    await rig.entryIn('Any Size', DownloadEntryState.finished);
    final footer = await rig.controller.storage.first;
    expect(footer.freeBytes, isNull);
    expect(
      DownloadsText.storageSummary(footer),
      endsWith('free space unknown'),
    );
  });

  test('with only Wi-Fi allowed, a title waits on mobile data and starts '
      'when Wi-Fi appears, with no user action', () async {
    rig.connectivity.kind = NetworkKind.cellular;
    await rig.launch();
    rig.offer('roam', 'roam.mp3', wiringAudio);

    expect(await rig.acquire('roam', 'Roaming'), isA<DownloadStarted>());
    final waiting = await rig.entryIn('Roaming', DownloadEntryState.waiting);
    expect(waiting.entry.stateReason, WaitingReason.wifi.code);

    rig.connectivity.kind = NetworkKind.wifi;
    await rig.entryIn('Roaming', DownloadEntryState.finished);
  });

  test(
    'offline holds new starts, and going back online resumes them',
    () async {
      rig.connectivity.kind = NetworkKind.offline;
      await rig.launch();
      rig.offer('dark', 'dark.mp3', wiringAudio);

      expect(await rig.acquire('dark', 'Underground'), isA<DownloadStarted>());
      final waiting = await rig.entryIn(
        'Underground',
        DownloadEntryState.waiting,
      );
      expect(waiting.entry.stateReason, WaitingReason.network.code);

      rig.connectivity.kind = NetworkKind.wifi;
      await rig.entryIn('Underground', DownloadEntryState.finished);
    },
  );

  test('the Downloads tab runs on the real manager, empty at first', () async {
    await rig.launch();
    expect(rig.controller, isA<ManagerDownloadsController>());
    expect(await rig.controller.items.first, isEmpty);
  });
}
